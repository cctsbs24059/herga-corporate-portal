require "json"
require "digest"
require "time"

module InfrastructureServices
  class ConfigurationImporter
    MAX_FILE_SIZE = 100.megabytes
    MAX_TARGETS = 2_000
    MAX_RESOURCES = 200_000

    UUID_PATTERN =
      /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    TARGET_STATUSES = %w[
      Successful Partial Failed
    ].freeze

    def initialize(path:, collector_name:)
      @path = path
      @collector_name = collector_name
    end

    def call
      raise ArgumentError, "Discovery file missing" unless
        File.file?(@path)

      raise ArgumentError, "Discovery file too large" if
        File.size(@path) > MAX_FILE_SIZE

      raw = File.binread(@path)

      @digest = Digest::SHA256.hexdigest(raw)

      @payload = JSON.parse(
        raw.force_encoding("UTF-8").delete_prefix("\uFEFF")
      )

      validate!

      collector = InfrastructureDiscoveryCollector.find_by!(
        name: @collector_name,
        status: "Active"
      )

      InfrastructureConfigurationRun.transaction do
        collector.lock!

        existing = InfrastructureConfigurationRun.find_by(
          source_digest: @digest
        )

        if existing
          unless existing.infrastructure_discovery_collector_id ==
                 collector.id
            raise ArgumentError, "Payload belongs to another collector"
          end

          return existing
        end

        if InfrastructureConfigurationRun.exists?(
          execution_identifier: @payload.fetch("execution_id")
        )
          raise ArgumentError, "Execution identifier already exists"
        end

        run = InfrastructureConfigurationRun.create!(
          infrastructure_discovery_collector: collector,
          execution_identifier: @payload.fetch("execution_id"),
          source_digest: @digest,
          status: "Failed",
          started_at: timestamp(@payload.fetch("started_at")),
          completed_at: timestamp(@payload.fetch("completed_at")),
          targets_total: @payload.fetch("targets").size,
          metadata: {
            "schema_version" => @payload.fetch("schema_version"),
            "collector_hostname" => @payload["collector_hostname"],
            "population_completeness_verified" => false,
            "automatic_removal_enabled" => false
          }
        )

        counters = Hash.new(0)

        @payload.fetch("targets").each do |target|
          import_target!(run, target, counters)
        end

        status =
          if counters["Successful"] == run.targets_total
            "Successful"
          elsif counters["Successful"].positive? ||
                counters["Partial"].positive?
            "Partial"
          else
            "Failed"
          end

        run.update!(
          status: status,
          targets_successful: counters["Successful"],
          targets_partial: counters["Partial"],
          targets_failed: counters["Failed"],
          targets_quarantined: counters["Quarantined"],
          resources_observed: counters[:observed],
          resources_reconciled: counters[:reconciled],
          resources_quarantined: counters[:quarantined_resources]
        )

        collector.update!(last_seen_at: Time.current)

        run
      end
    end

    private

    def timestamp(value)
      raise ArgumentError, "Invalid timestamp" unless
        value.is_a?(String)

      Time.iso8601(value)
    end

    def valid_hostname?(value)
      value.is_a?(String) &&
        value.length.between?(1, 253) &&
        value.split(".", -1).all? do |label|
          label.match?(
            /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i
          )
        end
    end

    def valid_string?(value, maximum)
      value.is_a?(String) &&
        value.valid_encoding? &&
        value.strip.present? &&
        value.length <= maximum &&
        !value.match?(/[[:cntrl:]]/)
    end

    def validate!
      unless @payload.is_a?(Hash) &&
             @payload["schema_version"] == 1 &&
             @payload["discovery_type"] ==
               "EnterpriseServiceConfiguration"
        raise ArgumentError, "Unsupported discovery payload"
      end

      unless @payload["execution_id"].is_a?(String) &&
             @payload["execution_id"].match?(UUID_PATTERN)
        raise ArgumentError, "Invalid execution identifier"
      end

      started = timestamp(@payload.fetch("started_at"))
      completed = timestamp(@payload.fetch("completed_at"))

      raise ArgumentError, "Invalid execution chronology" if
        completed < started

      targets = @payload.fetch("targets")

      unless targets.is_a?(Array) &&
             targets.size.between?(1, MAX_TARGETS)
        raise ArgumentError, "Invalid target population"
      end

      names = {}
      total_resources = 0

      targets.each do |target|
        raise ArgumentError, "Invalid target object" unless
          target.is_a?(Hash)

        name = target.fetch("target")

        raise ArgumentError, "Invalid target hostname" unless
          valid_hostname?(name)

        key = name.downcase

        raise ArgumentError, "Duplicate target: #{name}" if names[key]

        names[key] = true

        unless TARGET_STATUSES.include?(target["status"])
          raise ArgumentError, "Invalid target status: #{name}"
        end

        observed = timestamp(target.fetch("observed_at"))

        unless observed.between?(started - 5.minutes,
                                 completed + 5.minutes)
          raise ArgumentError, "Invalid observation chronology"
        end

        %w[resources checks errors].each do |field|
          unless target[field].is_a?(Array)
            raise ArgumentError, "Invalid #{field}: #{name}"
          end
        end

        if target["status"] == "Successful" &&
           target["errors"].any?
          raise ArgumentError, "Inconsistent successful status"
        end

        total_resources += target["resources"].size

        raise ArgumentError, "Resource limit exceeded" if
          total_resources > MAX_RESOURCES

        identities = {}

        target["resources"].each do |resource|
          validate_resource!(resource)

          identity = [
            resource.fetch("resource_type"),
            resource.fetch("external_id").downcase
          ]

          if identities[identity]
            raise ArgumentError, "Duplicate resource: #{name}"
          end

          identities[identity] = true
        end
      end
    end

    def validate_resource!(resource)
      raise ArgumentError, "Invalid resource object" unless
        resource.is_a?(Hash)

      unless InfrastructureConfigurationResource::RESOURCE_TYPES.include?(
        resource["resource_type"]
      )
        raise ArgumentError, "Unsupported resource type"
      end

      unless valid_string?(resource["external_id"], 1024) &&
             valid_string?(resource["name"], 1024)
        raise ArgumentError, "Invalid resource identity"
      end

      unless resource["properties"].is_a?(Hash)
        raise ArgumentError, "Invalid resource properties"
      end
    end

    def import_target!(run, target, counters)
      hostname = target.fetch("target").downcase
      reported = target["reported_fqdn"]
      observed_at = timestamp(target.fetch("observed_at"))
      resources = target.fetch("resources")

      matches = InfrastructureAsset.where(
        "LOWER(fqdn) = ?", hostname
      ).limit(2).to_a

      asset = matches.one? ? matches.first : nil

      asset.lock! if asset

      status = target.fetch("status")
      identity_status = "NotVerified"
      quarantine_reason = nil

      if matches.empty?
        quarantine_reason = "Infrastructure asset not found"
      elsif matches.size > 1
        quarantine_reason = "Ambiguous infrastructure identity"
      elsif asset.status == "Retired"
        quarantine_reason = "Infrastructure asset retired"
      elsif status != "Failed"
        if !valid_hostname?(reported)
          quarantine_reason = "Missing or invalid reported identity"
        elsif reported.downcase != hostname
          quarantine_reason = "Reported hostname mismatch"
        else
          identity_status = "Verified"
        end
      end

      if quarantine_reason
        status = "Quarantined"
        identity_status = "Quarantined"
      end

      diagnostics = target.fetch("errors").deep_dup

      if quarantine_reason
        diagnostics << {
          "component" => "IdentityVerification",
          "message" => quarantine_reason
        }
      end

      run.infrastructure_configuration_observations.create!(
        infrastructure_asset: asset,
        target_hostname: hostname,
        reported_fqdn: reported,
        observed_at: observed_at,
        status: status,
        identity_status: identity_status,
        resources: resources,
        component_checks: target.fetch("checks"),
        diagnostics: diagnostics
      )

      counters[status] += 1
      counters[:observed] += resources.size

      if status == "Quarantined"
        counters[:quarantined_resources] += resources.size
        return
      end

      return if status == "Failed"

      resources.each do |resource|
        reconcile!(run, asset, resource, observed_at)
        counters[:reconciled] += 1
      end
    end

    def reconcile!(run, asset, resource, observed_at)
      record = InfrastructureConfigurationResource.find_or_initialize_by(
        infrastructure_asset: asset,
        resource_type: resource.fetch("resource_type"),
        external_id: resource.fetch("external_id").downcase
      )

      if record.persisted? &&
         record.last_observed_at > observed_at
        return
      end

      record.assign_attributes(
        name: resource.fetch("name"),
        properties: resource.fetch("properties"),
        last_discovery_run: run,
        first_observed_at: [
          record.first_observed_at,
          observed_at
        ].compact.min,
        last_observed_at: observed_at
      )

      record.save!
    end
  end
end
