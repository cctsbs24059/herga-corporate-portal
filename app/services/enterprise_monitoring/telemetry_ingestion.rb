require "json"
require "digest"
require "bigdecimal"
require "time"

module EnterpriseMonitoring
  class TelemetryIngestion
    class ImportError < StandardError; end

    MAX_BYTES = 2.megabytes
    MAX_SAMPLES = 2000

    METRICS = {
      "Windows" => {
        "cpu.utilisation" => "percent",
        "memory.utilisation" => "percent",
        "disk.utilisation" => "percent",
        "disk.free_bytes" => "bytes",
        "system.uptime" => "seconds",
        "service.running" => "boolean"
      },
      "Linux" => {
        "cpu.utilisation" => "percent",
        "memory.utilisation" => "percent",
        "filesystem.utilisation" => "percent",
        "filesystem.free_bytes" => "bytes",
        "system.uptime" => "seconds",
        "system.load_1m" => "load",
        "service.running" => "boolean"
      },
      "HyperV" => {
        "cpu.utilisation" => "percent",
        "memory.utilisation" => "percent",
        "vm.running" => "boolean",
        "vm.cpu.utilisation" => "percent",
        "vm.memory_bytes" => "bytes",
        "vm.count" => "count"
      },
      "Network" => {
        "interface.up" => "boolean",
        "interface.utilisation" => "percent",
        "interface.in_bytes" => "bytes",
        "interface.out_bytes" => "bytes",
        "packet.loss" => "percent",
        "system.uptime" => "seconds",
        "device.temperature" => "celsius"
      }
    }.freeze

    DIMENSION_REQUIRED = %w[
      disk.utilisation disk.free_bytes
      filesystem.utilisation filesystem.free_bytes
      service.running vm.running vm.cpu.utilisation
      vm.memory_bytes interface.up interface.utilisation
      interface.in_bytes interface.out_bytes
    ].freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor, roles: roles, permission: :manage
      )
    end

    def import!(target_id:, content:)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: :manage
      )

      raw = content.to_s

      fail_import!("Invalid payload size") if
        raw.empty? || raw.bytesize > MAX_BYTES

      payload = JSON.parse(raw, max_nesting: 12)

      fail_import!("Invalid payload") unless payload.is_a?(Hash)
      fail_import!("Unsupported schema") unless payload["schema_version"] == 1

      platform = payload["platform"]
      catalogue = METRICS[platform]

      fail_import!("Unsupported platform") unless catalogue

      collector = payload["collector_code"]
      execution = payload["execution_id"]

      fail_import!("Invalid collector code") unless
        collector.is_a?(String) &&
        collector.match?(/\A[A-Z0-9_-]{1,80}\z/)

      fail_import!("Invalid execution identifier") unless
        execution.is_a?(String) &&
        execution.match?(/\A[A-Za-z0-9_.:-]{1,100}\z/)

      timestamp = payload["observed_at"]

      fail_import!("Timestamp requires explicit timezone") unless
        timestamp.is_a?(String) &&
        timestamp.match?(/(?:Z|[+-]\d{2}:\d{2})\z/)

      observed_at = Time.iso8601(timestamp)

      fail_import!("Future telemetry rejected") if
        observed_at > Time.current

      rows = payload["samples"]

      fail_import!("Invalid sample population") unless
        rows.is_a?(Array) &&
        rows.size.between?(1, MAX_SAMPLES)

      digest = Digest::SHA256.hexdigest(raw)

      samples = rows.map do |row|
        normalise(row, catalogue)
      end

      identities = samples.map do |row|
        [ row[:metric_name], row[:dimension] ]
      end

      fail_import!("Duplicate metric identity in payload") unless
        identities.uniq.size == identities.size

      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        target = EnterpriseMonitoringTarget.lock.find(target_id)
        profile = target.enterprise_monitoring_profile
        ci = target.cmdb_configuration_item

        fail_import!("Target is not authorised for telemetry") unless
          target.active? &&
          profile.active? &&
          profile.monitoring_type == "Telemetry" &&
          Health.eligible_ci?(ci)

        fail_import!("Configuration item identity mismatch") unless
          payload["configuration_item_id"].is_a?(Integer) &&
          payload["configuration_item_id"] == ci.id

        scope = EnterpriseTelemetrySample.where(
          enterprise_monitoring_target: target,
          collector_code: collector,
          execution_id: execution
        )

        if scope.exists?
          fail_import!("Conflicting execution replay") unless
            scope.count == samples.size &&
            scope.where.not(source_sha256: digest).none?

          next {
            imported: 0,
            duplicates: samples.size,
            execution_id: execution
          }
        end

        samples.each do |attributes|
          EnterpriseTelemetrySample.create!(
            attributes.merge(
              enterprise_monitoring_target: target,
              imported_by: @actor,
              platform: platform,
              collector_code: collector,
              execution_id: execution,
              observed_at: observed_at,
              source_sha256: digest
            )
          )
        end

        EnterpriseMonitoringEvent.create!(
          enterprise_monitoring_profile: profile,
          enterprise_monitoring_target: target,
          actor: @actor,
          action: "TelemetryImported",
          rationale: "Structured telemetry evidence imported",
          occurred_at: Time.current,
          details: {
            platform: platform,
            collector_code: collector,
            execution_id: execution,
            sample_count: samples.size,
            source_sha256: digest
          }
        )

        {
          imported: samples.size,
          duplicates: 0,
          execution_id: execution
        }
      end

    rescue JSON::ParserError, ArgumentError => error
      raise ImportError, "Invalid telemetry payload: #{error.message}"
    end

    private

    def normalise(row, catalogue)
      fail_import!("Invalid metric record") unless row.is_a?(Hash)

      metric = row["metric_name"]
      unit = catalogue[metric]

      fail_import!("Unsupported metric") unless unit

      fail_import!("Metric unit mismatch") unless row["unit"] == unit

      dimension = row.fetch("dimension", "")

      fail_import!("Invalid metric dimension") unless
        dimension.is_a?(String) &&
        dimension.length <= 200 &&
        !dimension.match?(/[[:cntrl:]]/)

      fail_import!("Metric dimension required") if
        DIMENSION_REQUIRED.include?(metric) &&
        dimension.strip.empty?

      value = row["value"]

      fail_import!("Metric value must be numeric") unless
        value.is_a?(Numeric)

      decimal = BigDecimal(value.to_s)

      fail_import!("Invalid metric value") unless
        decimal.finite? &&
        decimal >= 0 &&
        decimal < 10**18

      fail_import!("Percentage exceeds 100") if
        unit == "percent" && decimal > 100

      fail_import!("Invalid boolean metric") if
        unit == "boolean" && ![ 0, 1 ].include?(decimal)

      fail_import!("Invalid integer metric") if
        %w[count bytes].include?(unit) && decimal.frac != 0

      {
        metric_name: metric,
        unit: unit,
        dimension: dimension,
        metric_value: decimal,
        metadata: {}
      }
    end

    def fail_import!(message)
      raise ImportError, message
    end
  end
end
