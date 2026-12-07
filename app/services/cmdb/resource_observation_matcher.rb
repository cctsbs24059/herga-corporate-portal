module Cmdb
  class ResourceObservationMatcher
    VERSION = "1.0".freeze

    PROVIDERS = {
      "VirtualMachine" => "VirtualMachines",
      "VirtualSwitch" => "VirtualSwitches",
      "VirtualNetworkAdapter" => "VirtualNetworkAdapters",
      "VirtualDisk" => "VirtualDisks",
      "HostVolume" => "HostVolumes",
      "HyperVHost" => "VirtualMachines",
      "DNSZone" => "DnsZones",
      "SMBShare" => "SmbShares",
      "DHCPScope" => "DhcpScopes"
    }.freeze

    def normalize(value)
      value.to_s.strip.downcase
    end

    def same?(left, right)
      normalize(left).present? &&
        normalize(left) == normalize(right)
    end

    def provider_for(row)
      case row.fetch("source_record_type")
      when "InfrastructureServiceInstance"
        "WindowsServices"
      when "InfrastructureTopologyResource",
           "InfrastructureConfigurationResource"
        PROVIDERS[row["resource_type"]]
      end
    end

    def call(row:, payload:)
      type = row.fetch("source_record_type")

      if %w[DirectoryForest DirectoryDomain].include?(type)
        return directory_match(row, payload)
      end

      provider = provider_for(row)

      return result("ResourceAdapterPending") unless provider
      return result("HostCollectionException", provider) unless payload

      unless same?(row["host"], payload["actual_host"])
        return result("HostIdentityMismatch", provider)
      end

      section = payload.fetch("sections", {})[provider]

      unless section && section["status"] == "Successful"
        return result("ProviderUnavailable", provider)
      end

      records = section["records"]

      unless records.is_a?(Array) &&
             section["count"] == records.size
        return result("ObservationStructureInvalid", provider)
      end

      case row["resource_type"]
      when "VirtualMachine", "VirtualSwitch"
        identifier = row["resource_key"]

        matches = records.select do |record|
          same?(identifier, record["id"])
        end

      when "VirtualNetworkAdapter"
        identifier = row["resource_key"]
        parent = row["parent_key"]

        return result("ResourceAdapterPending", provider) if
          identifier.blank? || parent.blank?

        matches = records.select do |record|
          same?(identifier, record["id"]) &&
            same?(parent, record["vm_id"])
        end

      when "HostVolume"
        identifier = row["resource_key"]

        matches = records.select do |record|
          same?(identifier, record["unique_id"])
        end

      when "VirtualDisk", "HyperVHost",
           "DNSZone", "SMBShare", "DHCPScope"
        # These resource types require their original importer
        # identity construction rules. Do not guess from names.
        return result("ResourceAdapterPending", provider)

      else
        if type == "InfrastructureServiceInstance"
          # The persisted instance key may represent a feature,
          # service category or composite identity.
          return result("ResourceAdapterPending", provider)
        end

        return result("ResourceAdapterPending", provider)
      end

      classify_matches(
        matches,
        provider,
        section["observed_at"]
      )
    end

    private

    def directory_match(row, payload)
      return result("HostCollectionException") unless payload

      unless same?(
        row["directory_name"],
        payload["actual_identity"]
      ) && same?(
        row["directory_kind"],
        payload["directory_kind"]
      )
        return result("ResourceIdentityMismatch")
      end

      # Directory name agreement alone does not establish
      # immutable domain or forest identity.
      result(
        "DirectoryNameMatched",
        "ActiveDirectory",
        observed_at: payload["observed_at"],
        matched_count: 1
      )
    end

    def classify_matches(matches, provider, observed_at)
      case matches.size
      when 0
        result(
          "ResourceNotObserved",
          provider,
          observed_at: observed_at
        )
      when 1
        result(
          "ExactResourceMatch",
          provider,
          observed_at: observed_at,
          matched_count: 1,
          observation: matches.first
        )
      else
        result(
          "AmbiguousResourceMatch",
          provider,
          observed_at: observed_at,
          matched_count: matches.size
        )
      end
    end

    def result(classification, provider = nil, **attributes)
      {
        classification: classification,
        provider: provider,
        matched_count: 0,
        observed_at: nil,
        observation: nil,
        automatic_activation_authorised: false
      }.merge(attributes)
    end
  end
end
