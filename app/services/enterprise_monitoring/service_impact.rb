module EnterpriseMonitoring
  class ServiceImpact
    def call(configuration_item_ids:)
      ids = Array(configuration_item_ids)
        .map { |id| Integer(id) }
        .uniq

      eligible_ids = CmdbConfigurationItem
        .where(id: ids, retired_at: nil)
        .where.not(status: "Retired")
        .pluck(:id)

      dependencies = CmdbServiceDependency
        .where(
          status: "Active",
          cmdb_configuration_item_id: eligible_ids
        )
        .joins(:cmdb_business_service)
        .where(cmdb_business_services: { status: "Active" })
        .includes(:cmdb_business_service)

      services = dependencies
        .group_by(&:cmdb_business_service_id)
        .map do |service_id, records|
          service = records.first.cmdb_business_service

          {
            business_service_id: service_id,
            business_service_name: service.name,
            affected_configuration_item_ids:
              records.map(&:cmdb_configuration_item_id).uniq.sort,
            affected_configuration_items:
              records.map(&:cmdb_configuration_item_id).uniq.size,
            dependency_count: records.size,
            impact_status: "PotentiallyAffected"
          }
        end

      {
        evaluated_configuration_items: eligible_ids.size,
        affected_business_services: services.size,
        services: services.sort_by do |service|
          [
            -service[:affected_configuration_items],
            service[:business_service_id]
          ]
        end
      }
    end
  end
end
