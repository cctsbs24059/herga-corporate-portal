module EnterpriseIntegration
  class DependencyCoverage
    def self.call
      total = CmdbConfigurationItem.count

      direct = CmdbServiceDependency
        .joins(:cmdb_configuration_item, :cmdb_business_service)
        .distinct
        .count(:cmdb_configuration_item_id)

      relationships = CmdbRelationship.count

      connected_ids = CmdbRelationship
        .pluck(:source_ci_id, :target_ci_id)
        .flatten
        .uniq

      connected = CmdbConfigurationItem
        .where(id: connected_ids)
        .count

      services = CmdbBusinessService.count

      linked_services = CmdbServiceDependency
        .joins(:cmdb_business_service, :cmdb_configuration_item)
        .distinct
        .count(:cmdb_business_service_id)

      {
        configuration_items: total,
        relationship_records: relationships,
        connected_configuration_items: connected,
        disconnected_configuration_items: total - connected,
        direct_service_coverage: metric(total, direct),
        business_service_coverage: metric(
          services, linked_services
        ),
        relationship_type_distribution:
          CmdbRelationship.joins(:cmdb_relationship_type)
            .group("cmdb_relationship_types.code").count,
        configuration_item_status:
          CmdbConfigurationItem.group(:status).count,
        configuration_item_criticality:
          CmdbConfigurationItem.group(:criticality).count,
        qualifications: [
          "Coverage includes registered historical relationships.",
          "Connectivity does not establish dependency direction.",
          "Service association does not establish an outage.",
          "Unknown lifecycle status is not evidence of availability.",
          "Transitive impact requires approved relationship semantics."
        ],
        read_only: true
      }
    end

    def self.metric(total, covered)
      unless covered.between?(0, total)
        raise ArgumentError, "Invalid coverage population"
      end

      {
        total: total,
        covered: covered,
        uncovered: total - covered,
        percentage: total.zero? ? nil :
          (covered * 100.0 / total).round(2)
      }
    end
  end
end
