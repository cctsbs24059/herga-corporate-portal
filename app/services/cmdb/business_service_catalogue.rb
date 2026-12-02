module Cmdb
  class BusinessServiceCatalogue
    DEFINITIONS = [
      {
        identifier: "HERGA-SVC-001",
        name: "Enterprise Identity and Authentication",
        types: %w[
          directory_forest directory_domain domain_controller
          federation_service
        ]
      },
      {
        identifier: "HERGA-SVC-002",
        name: "Enterprise DNS and Name Resolution",
        types: %w[
          dns_service dns_zone dns_forwarder
        ]
      },
      {
        identifier: "HERGA-SVC-003",
        name: "Corporate File and Storage Services",
        types: %w[
          smb_share host_volume storage_appliance nas san
        ]
      },
      {
        identifier: "HERGA-SVC-004",
        name: "Distributed File System Services",
        types: %w[
          dfs_namespace dfs_folder dfs_folder_target
          dfs_replication
        ]
      },
      {
        identifier: "HERGA-SVC-005",
        name: "Enterprise Virtualisation Services",
        types: %w[
          hyperv_host virtual_machine virtual_switch
          virtual_network_adapter virtual_disk
          failover_cluster cluster_node cluster_group
          vmware_host
        ]
      },
      {
        identifier: "HERGA-SVC-006",
        name: "Remote Desktop and Workplace Services",
        types: %w[
          rds_deployment rds_connection_broker
          rds_session_host rds_gateway rds_web_access
          rds_licensing rds_collection remote_access_service
        ]
      },
      {
        identifier: "HERGA-SVC-007",
        name: "Corporate Web Application Hosting",
        types: %w[
          web_server iis_website iis_application_pool
          iis_binding
        ]
      },
      {
        identifier: "HERGA-SVC-008",
        name: "Enterprise Database Services",
        types: %w[
          sql_server_instance windows_internal_database
          postgresql_instance database
        ]
      },
      {
        identifier: "HERGA-SVC-009",
        name: "Enterprise Certificate Services",
        types: %w[
          certificate_authority
        ]
      },
      {
        identifier: "HERGA-SVC-010",
        name: "Enterprise Network Authentication",
        types: %w[
          network_policy_server
        ]
      },
      {
        identifier: "HERGA-SVC-011",
        name: "Infrastructure Update Management",
        types: %w[
          update_service
        ]
      },
      {
        identifier: "HERGA-SVC-012",
        name: "Enterprise Backup and Recovery",
        types: %w[
          backup_service
        ]
      },
      {
        identifier: "HERGA-SVC-013",
        name: "HERGA Corporate Portal",
        types: []
      }
    ].freeze

    def self.install!
      raise "Development environment required" unless
        Rails.env.development?

      created = 0
      preserved = 0

      identifiers = DEFINITIONS.map do |definition|
        definition.fetch(:identifier)
      end

      raise "Duplicate service definitions" unless
        identifiers.uniq.size == identifiers.size

      required_types = DEFINITIONS.flat_map do |definition|
        definition.fetch(:types)
      end.uniq

      missing_types = required_types -
        CmdbCiType.active.pluck(:code)

      raise "Missing CI classifications" if
        missing_types.any?

      ApplicationRecord.transaction do
        DEFINITIONS.each do |definition|
          service = CmdbBusinessService.find_or_initialize_by(
            service_identifier: definition.fetch(:identifier)
          )

          if service.persisted?
            preserved += 1
            next
          end

          service.assign_attributes(
            name: definition.fetch(:name),
            status: "Planned",
            criticality: "Unknown",
            description:
              "Proposed enterprise service awaiting governance approval",
            metadata: {
              "catalogue_source" => "HERGAProposedCatalogue",
              "governance_state" => "PendingReview",
              "catalogue_version" => "1"
            }
          )

          service.save!

          created += 1
        end
      end

      {
        definitions: DEFINITIONS.size,
        created: created,
        preserved: preserved
      }
    end
  end
end
