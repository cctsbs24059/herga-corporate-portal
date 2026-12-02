require "json"
require "digest"

module InfrastructureServices
  class WindowsObservationImporter
    MAX_BYTES = 50.megabytes
    MAX_TARGETS = 2_000

    def initialize(path:, collector_name:)
      @path = Pathname.new(path)
      @collector_name = collector_name
    end

    def call
      raise ArgumentError, "File not found" unless @path.file?
      raise ArgumentError, "File too large" if @path.size > MAX_BYTES

      raw = @path.binread
      digest = Digest::SHA256.hexdigest(raw)

      payload = JSON.parse(
        raw.force_encoding("UTF-8").delete_prefix("\uFEFF")
      )

      validate_payload!(payload)

      collector = InfrastructureDiscoveryCollector.active.find_by!(
        name: @collector_name
      )

      existing = InfrastructureServiceDiscoveryRun.find_by(
        source_digest: digest
      )

      return existing if existing

      run = nil

      InfrastructureServiceDiscoveryRun.transaction do
        collector.lock!

        existing = InfrastructureServiceDiscoveryRun.find_by(
          source_digest: digest
        )

        if existing
          run = existing
          next
        end

        run = InfrastructureServiceDiscoveryRun.create!(
          infrastructure_discovery_collector: collector,
          execution_identifier: payload.fetch("execution_id"),
          source_digest: digest,
          status: "Running",
          started_at: Time.current,
          targets_total: payload.fetch("targets").size
        )

        counts = Hash.new(0)

        payload.fetch("targets").each do |target|
          result = import_target!(run, target)
          counts[result] += 1
        end

        successful = counts["Successful"]
        partial = counts["Partial"]
        failed = counts["Failed"]
        unmatched = counts["Unmatched"]

        status =
          if successful == run.targets_total
            "Successful"
          elsif successful.positive? || partial.positive?
            "Partial"
          else
            "Failed"
          end

        run.update!(
          status: status,
          targets_successful: successful,
          targets_partial: partial,
          targets_failed: failed,
          targets_unmatched: unmatched,
          completed_at: Time.current
        )

        collector.update!(last_seen_at: Time.current)
      end

      run
    end

    private

    def validate_payload!(payload)
      unless payload.is_a?(Hash) &&
             payload["schema_version"] == 1
        raise ArgumentError, "Unsupported observation schema"
      end

      identifier = payload.fetch("execution_id").to_s

      unless identifier.match?(
        /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
      )
        raise ArgumentError, "Invalid execution identifier"
      end

      targets = payload.fetch("targets")

      unless targets.is_a?(Array) &&
             targets.size.between?(1, MAX_TARGETS)
        raise ArgumentError, "Invalid target population"
      end

      names = targets.map do |target|
        raise ArgumentError, "Invalid target" unless target.is_a?(Hash)

        name = target.fetch("target").to_s.strip.downcase

        unless name.match?(
          /\A[a-z0-9][a-z0-9.-]{0,252}\z/
        )
          raise ArgumentError, "Invalid target hostname"
        end

        unless %w[Successful Partial Failed].include?(target["status"])
          raise ArgumentError, "Invalid observation status"
        end

        unless target.fetch("features", []).is_a?(Array) &&
               target.fetch("services", []).is_a?(Array)
          raise ArgumentError, "Invalid observation collections"
        end

        name
      end

      if names.uniq.size != names.size
        raise ArgumentError, "Duplicate target observations"
      end
    end

    def import_target!(run, target)
      hostname = target.fetch("target").to_s.strip.downcase

      matches = InfrastructureAsset.where(
        "LOWER(fqdn) = ?", hostname
      ).limit(2).to_a

      asset = matches.one? ? matches.first : nil

      status = target.fetch("status")

      if asset.nil?
        status = "Unmatched"
      end

      if asset && status != "Failed"
        reported = target["reported_fqdn"].to_s.downcase

        if reported != hostname
          status = "Unmatched"
          asset = nil
        end
      end

      InfrastructureServiceObservation.create!(
        infrastructure_service_discovery_run: run,
        infrastructure_asset: asset,
        target_hostname: hostname,
        status: status,
        hardware: target["hardware"] || {},
        operating_system: target["operating_system"] || {},
        installed_features: target["features"] || [],
        windows_services: target["services"] || [],
        diagnostics: target["errors"] || [],
        observed_at: Time.iso8601(target.fetch("observed_at"))
      )

      if asset && %w[Successful Partial].include?(status)
        reconcile_roles!(run, asset, target)
      end

      status
    end

    def reconcile_roles!(run, asset, target)
      observed_at = Time.iso8601(target.fetch("observed_at"))

      target.fetch("features", []).each do |feature|
        code = WindowsRoleMapping.service_code(feature["name"])
        next unless code

        reconcile_instance!(
          run: run,
          asset: asset,
          code: code,
          key: code,
          name: feature["display_name"].presence || code,
          status: "Installed",
          observed_at: observed_at,
          metadata: feature
        )
      end

      target.fetch("services", []).each do |service|
        name = service["name"].to_s

        code =
          if name.upcase.in?(%w[
            MSSQL$MICROSOFT##WID
            MSSQL$MICROSOFT##SSEE
          ])
            "windows_internal_database"
          elsif name.match?(/\A(?:MSSQLSERVER|MSSQL\$[^\s]+)\z/i)
            "sql_server"
          elsif name.match?(/\Apostgresql(?:-|\z)/i)
            "postgresql"
          end

        next unless code

        status =
          case service["state"]
          when "Running" then "Running"
          when "Stopped" then "Stopped"
          else "Unknown"
          end

        reconcile_instance!(
          run: run,
          asset: asset,
          code: code,
          key: name.downcase,
          name: service["display_name"].presence || name,
          status: status,
          observed_at: observed_at,
          metadata: service
        )
      end
    end

    def reconcile_instance!(run:, asset:, code:, key:, name:,
                            status:, observed_at:, metadata:)
      type = InfrastructureServiceType.find_by!(code: code)

      asset.lock!

      instance = InfrastructureServiceInstance.find_or_initialize_by(
        infrastructure_asset: asset,
        infrastructure_service_type: type,
        instance_key: key
      )

      return if instance.last_observed_at &&
                instance.last_observed_at > observed_at

      instance.assign_attributes(
        name: name,
        status: status,
        source: "WindowsCollector",
        last_discovery_run: run,
        first_observed_at: instance.first_observed_at || observed_at,
        last_observed_at: observed_at,
        metadata: metadata
      )

      instance.save!
    end
  end
end
