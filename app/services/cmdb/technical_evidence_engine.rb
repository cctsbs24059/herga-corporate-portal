require "digest"
require "json"

module Cmdb
  class TechnicalEvidenceEngine
    VERSION = "1.0".freeze

    class DirectoryAdapter
      def call(record)
        {
          kind: "DirectoryDiscovery",
          observed_at: record.last_successful_discovery_at,
          collection_successful:
            record.discovery_status == "Successful",
          resource_state_verified:
            record.status == "Active" &&
            record.discovery_status == "Successful",
          discovery_run_id: nil,
          observation_state: record.discovery_status,
          conflicting_evidence:
            record.last_discovered_at.present? &&
            record.last_successful_discovery_at.present? &&
            record.last_discovered_at >
              record.last_successful_discovery_at
        }
      end
    end

    class ServiceAdapter
      def call(record)
        metadata = record.metadata || {}

        {
          kind: "ServiceObservation",
          observed_at: record.last_observed_at,
          discovery_run_id: record.last_discovery_run_id,
          observation_state: record.status,
          collection_successful: false,
          resource_state_verified:
            record.status == "Running" &&
            metadata["state"].to_s.casecmp("running").zero?,
          conflicting_evidence:
            record.status == "Running" &&
            metadata["state"].present? &&
            !metadata["state"].to_s.casecmp("running").zero?
        }
      end
    end

    class TopologyAdapter
      def call(record)
        properties = record.properties || {}

        state_verified =
          case record.resource_type
          when "VirtualMachine"
            properties["state"].to_s.casecmp("running").zero?
          when "HostVolume"
            properties["health_status"].to_s.casecmp("healthy").zero?
          else
            false
          end

        {
          kind: "TopologyObservation",
          observed_at: record.last_observed_at,
          discovery_run_id: record.last_discovery_run_id,
          observation_state: record.resource_type,
          collection_successful: false,
          resource_state_verified: state_verified,
          conflicting_evidence: false
        }
      end
    end

    class ConfigurationAdapter
      def call(record)
        {
          kind: "ConfigurationObservation",
          observed_at:
            record.has_attribute?(:last_observed_at) ?
              record.last_observed_at : nil,
          discovery_run_id:
            record.has_attribute?(:last_discovery_run_id) ?
              record.last_discovery_run_id : nil,
          observation_state:
            record.has_attribute?(:resource_type) ?
              record.resource_type : "Unknown",
          collection_successful: false,
          resource_state_verified: false,
          conflicting_evidence: false
        }
      end
    end

    ADAPTERS = {
      "DirectoryForest" => DirectoryAdapter,
      "DirectoryDomain" => DirectoryAdapter,
      "InfrastructureServiceInstance" => ServiceAdapter,
      "InfrastructureTopologyResource" => TopologyAdapter,
      "InfrastructureConfigurationResource" => ConfigurationAdapter
    }.freeze

    def initialize(now: Time.current)
      @now = now
    end

    def call(configuration_item:, reference:)
      adapter = ADAPTERS[reference.source_record_type]

      return nil unless adapter
      return nil unless reference.status == "Active"
      return nil unless reference.approved_source?
      return nil unless reference.cmdb_configuration_item_id ==
        configuration_item.id

      identity = Cmdb::SourceIdentityVerification.new.call(
        configuration_item: configuration_item,
        reference: reference
      )

      return nil unless identity[:source_identity_verified] == true

      record = reference.source_record_type.constantize.find_by(
        id: reference.source_record_id
      )

      return nil unless record

      observation = adapter.new.call(record)

      # A database record digest is not a collector payload digest.
      # Never substitute one for the other.
      observation.merge(
        adapter_version: VERSION,
        source_record_type: reference.source_record_type,
        source_record_id: record.id,
        source_reference_id: reference.id,
        provenance_verified: false,
        resource_identity_verified: true,
        source_sha256: nil,
        persisted_record_sha256: Digest::SHA256.hexdigest(
          JSON.generate(record.attributes.sort.to_h)
        ),
        evidence_classification: "PersistedDiscoveryObservation",
        automatic_activation_authorised: false
      )
    end
  end
end
