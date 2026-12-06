require "openssl"
require "digest"
require "json"
require "time"

module EnterpriseMonitoring
  class CollectorGateway
    class SubmissionError < StandardError; end

    MAX_BYTES = 2.megabytes
    MAX_EVENTS = 500
    SIGNATURE_WINDOW = 300

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor, roles: roles, permission: :manage
      )
    end

    def submit!(collector_code:, target_id:, timestamp:, signature:, content:)
      raw = content.to_s

      reject!("Invalid submission size") if
        raw.empty? || raw.bytesize > MAX_BYTES

      timestamp = timestamp.to_s

      reject!("Invalid signature timestamp") unless
        timestamp.match?(/\A\d{10}\z/)

      reject!("Signature timestamp outside permitted window") if
        (Time.current.to_i - timestamp.to_i).abs > SIGNATURE_WINDOW

      reject!("Invalid signature") unless
        signature.to_s.match?(/\A[0-9a-f]{64}\z/)

      ApplicationRecord.transaction(requires_new: true) do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        collector = EnterpriseMonitoringCollector.lock.find_by!(
          code: collector_code
        )

        reject!("Collector inactive") unless collector.active?

        secret = ENV[collector.secret_env_key].to_s

        reject!("Collector secret unavailable") if secret.bytesize < 32

        digest = Digest::SHA256.hexdigest(raw)

        signed = [
          collector.code,
          target_id.to_s,
          timestamp,
          digest
        ].join("\n")

        expected = OpenSSL::HMAC.hexdigest("SHA256", secret, signed)

        reject!("Signature verification failed") unless
          ActiveSupport::SecurityUtils.secure_compare(
            expected, signature
          )

        target = EnterpriseMonitoringTarget.lock.find(target_id)

        reject!("Collector target outside authorised scope") unless
          EnterpriseCollectorTarget.exists?(
            enterprise_monitoring_collector: collector,
            enterprise_monitoring_target: target,
            active: true
          )

        reject!("Monitoring target inactive or ineligible") unless
          target.active? &&
          target.enterprise_monitoring_profile.active? &&
          target.enterprise_monitoring_profile.monitoring_type == "Telemetry" &&
          Health.eligible_ci?(target.cmdb_configuration_item)

        payload = JSON.parse(raw, max_nesting: 12)

        reject!("Invalid submission") unless payload.is_a?(Hash)
        reject!("Unsupported schema") unless payload["schema_version"] == 1

        reject!("Collector identity mismatch") unless
          payload["collector_code"] == collector.code

        reject!("Collector platform mismatch") unless
          payload["platform"] == collector.platform

        reject!("CMDB identity mismatch") unless
          payload["configuration_item_id"] == target.cmdb_configuration_item_id

        execution_id = payload["execution_id"]

        reject!("Invalid execution identity") unless
          execution_id.is_a?(String) &&
          execution_id.match?(/\A[A-Za-z0-9_.:-]{1,100}\z/)

        observed_at = parse_time(payload["observed_at"])

        reject!("Future observation") if observed_at > Time.current

        existing = EnterpriseCollectionExecution.find_by(
          enterprise_monitoring_collector: collector,
          execution_id: execution_id
        )

        if existing
          reject!("Conflicting execution replay") unless
            existing.source_sha256 == digest &&
            existing.enterprise_monitoring_target_id == target.id

          next existing
        end

        samples = payload.fetch("samples", [])
        events = payload.fetch("events", [])

        reject!("Invalid sample population") unless samples.is_a?(Array)
        reject!("Invalid event population") unless
          events.is_a?(Array) && events.size <= MAX_EVENTS

        reject!("Empty evidence submission") if
          samples.empty? && events.empty?

        normalised_events = events.map do |event|
          normalise_event(event, collector, observed_at)
        end

        sample_count = 0

        if samples.any?
          result = TelemetryIngestion.new(
            actor: @actor, roles: @roles
          ).import!(
            target_id: target.id,
            content: raw
          )

          reject!("Execution collides with existing telemetry") unless
            result[:duplicates].zero?

          sample_count = result[:imported]
        end

        execution = EnterpriseCollectionExecution.create!(
          enterprise_monitoring_collector: collector,
          enterprise_monitoring_target: target,
          submitted_by: @actor,
          execution_id: execution_id,
          source_sha256: digest,
          sample_count: sample_count,
          event_count: normalised_events.size,
          observed_at: observed_at,
          received_at: Time.current
        )

        normalised_events.each do |attributes|
          previous = EnterpriseOperationalEvent.find_by(
            enterprise_monitoring_target: target,
            fingerprint: attributes[:fingerprint]
          )

          next if previous

          EnterpriseOperationalEvent.create!(
            attributes.merge(
              enterprise_collection_execution: execution,
              enterprise_monitoring_target: target
            )
          )
        end

        execution
      end

    rescue JSON::ParserError, ArgumentError => error
      raise SubmissionError, "Invalid submission: #{error.message}"
    end

    private

    def parse_time(value)
      reject!("Timestamp requires explicit timezone") unless
        value.is_a?(String) &&
        value.match?(/(?:Z|[+-]\d{2}:\d{2})\z/)

      Time.iso8601(value)
    end

    def normalise_event(event, collector, observed_at)
      reject!("Invalid event") unless event.is_a?(Hash)

      %w[source_event_id source severity category message].each do |key|
        reject!("Missing event #{key}") unless
          event[key].is_a?(String) && event[key].present?
      end

      reject!("Unsupported event severity") unless
        EnterpriseOperationalEvent::SEVERITIES.include?(event["severity"])

      occurred_at = parse_time(event["occurred_at"])

      reject!("Event occurs after observation") if
        occurred_at > observed_at

      fingerprint = Digest::SHA256.hexdigest(
        JSON.generate([
          collector.code,
          event["source"],
          event["source_event_id"],
          occurred_at.utc.iso8601(6)
        ])
      )

      {
        source_event_id: event["source_event_id"],
        source: event["source"],
        severity: event["severity"],
        category: event["category"],
        message: event["message"],
        occurred_at: occurred_at,
        fingerprint: fingerprint
      }
    end

    def reject!(message)
      raise SubmissionError, message
    end
  end
end
