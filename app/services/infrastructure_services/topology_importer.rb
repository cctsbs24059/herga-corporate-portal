require "json"
require "digest"
require "time"

module InfrastructureServices
  class TopologyImporter
    MAX_BYTES = 100.megabytes
    MAX_TARGETS = 2_000
    MAX_RESOURCES = 100_000

    def initialize(path:, collector_name:)
      @path = Pathname.new(path)
      @collector_name = collector_name
    end

    def call
      raise ArgumentError, "File missing" unless @path.file?
      raise ArgumentError, "File too large" if @path.size > MAX_BYTES

      raw = @path.binread
      digest = Digest::SHA256.hexdigest(raw)

      payload = JSON.parse(
        raw.force_encoding("UTF-8").delete_prefix("\uFEFF")
      )

      validate!(payload)

      collector = InfrastructureDiscoveryCollector.active.find_by!(
        name: @collector_name
      )

      run = nil

      InfrastructureTopologyRun.transaction do
        collector.lock!

        existing = InfrastructureTopologyRun.find_by(
          source_digest: digest
        )

        if existing
          run = existing
          next
        end

        run = InfrastructureTopologyRun.create!(
          infrastructure_discovery_collector: collector,
          execution_identifier: payload.fetch("execution_id"),
          source_digest: digest,
          status: "Failed",
          targets_total: payload.fetch("targets").size,
          started_at: Time.iso8601(payload.fetch("started_at")),
          completed_at: Time.iso8601(payload.fetch("completed_at"))
        )

        counts = Hash.new(0)

        payload.fetch("targets").each do |target|
          counts[import_target!(run, target)] += 1
        end

        status =
          if counts["Successful"] == run.targets_total
            "Successful"
          elsif counts["Successful"].positive? ||
                counts["Partial"].positive?
            "Partial"
          else
            "Failed"
          end

        run.update!(
          status: status,
          targets_successful: counts["Successful"],
          targets_partial: counts["Partial"],
          targets_failed: counts["Failed"],
          targets_unmatched: counts["Unmatched"]
        )

        collector.update!(last_seen_at: Time.current)
      end

      run
    end

    private

    def normalise_hostname(value)
      value.to_s.strip.downcase.delete_suffix(".")
    end

    def valid_hostname?(value)
      return false unless value.length.between?(1, 253)

      value.split(".", -1).all? do |label|
        label.match?(
          /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/
        )
      end
    end

    def validate!(payload)
      unless payload.is_a?(Hash) &&
             payload["schema_version"] == 1 &&
             payload["discovery_type"] == "Virtualisation"
        raise ArgumentError, "Unsupported topology schema"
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

      names = []
      total = 0

      targets.each do |target|
        raw_name = target.fetch("target")
        name = normalise_hostname(raw_name)

        unless valid_hostname?(name)
          raise ArgumentError,
                "Invalid target hostname: #{raw_name.inspect}"
        end

        names << name

        unless %w[Successful Partial Failed].include?(target["status"])
          raise ArgumentError, "Invalid target status"
        end

        Time.iso8601(target.fetch("observed_at"))

        resources = target.fetch("resources")

        unless resources.is_a?(Array)
          raise ArgumentError, "Invalid resources"
        end

        total += resources.size
        identities = []

        resources.each do |resource|
          type = resource.fetch("type")
          key = resource.fetch("key").to_s
          name = resource.fetch("name").to_s

          unless InfrastructureTopologyResource::RESOURCE_TYPES.include?(type)
            raise ArgumentError, "Unsupported resource type"
          end

          if key.blank? || key.length > 1024 ||
             name.blank? || name.length > 1024
            raise ArgumentError, "Invalid resource identity"
          end

          unless resource.fetch("properties", {}).is_a?(Hash)
            raise ArgumentError, "Invalid resource properties"
          end

          identities << [ type, key.downcase ]
        end

        unless identities.uniq.size == identities.size
          raise ArgumentError, "Duplicate resource identity"
        end
      end

      raise ArgumentError, "Duplicate targets" unless names.uniq == names
      raise ArgumentError, "Resource limit exceeded" if total > MAX_RESOURCES
    end

    def import_target!(run, target)
      hostname = normalise_hostname(target.fetch("target"))

      matches = InfrastructureAsset.where(
        "LOWER(fqdn) = ?", hostname
      ).limit(2).to_a

      asset = matches.one? ? matches.first : nil
      status = target.fetch("status")

      if asset.nil?
        status = "Unmatched"
      elsif status != "Failed" &&
            normalise_hostname(target["reported_fqdn"]) != hostname
        asset = nil
        status = "Unmatched"
      end

      observed_at = Time.iso8601(target.fetch("observed_at"))

      InfrastructureTopologyObservation.create!(
        infrastructure_topology_run: run,
        infrastructure_asset: asset,
        target_hostname: hostname,
        status: status,
        observed_at: observed_at,
        resources: target.fetch("resources"),
        diagnostics: target.fetch("errors", [])
      )

      if asset && asset.status != "Retired" &&
         %w[Successful Partial].include?(status)

        asset.lock!

        target.fetch("resources").each do |resource|
          record = InfrastructureTopologyResource.find_or_initialize_by(
            infrastructure_asset: asset,
            resource_type: resource.fetch("type"),
            resource_key: resource.fetch("key").downcase
          )

          next if record.last_observed_at &&
                  record.last_observed_at > observed_at

          record.assign_attributes(
            name: resource.fetch("name"),
            parent_key: resource["parent_key"],
            properties: resource.fetch("properties", {}),
            first_observed_at: record.first_observed_at || observed_at,
            last_observed_at: observed_at,
            last_discovery_run: run
          )

          record.save!
        end
      end

      status
    end
  end
end
