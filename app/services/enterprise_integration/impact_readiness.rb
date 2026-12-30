module EnterpriseIntegration
  class ImpactReadiness
    def self.call
      ci_total = CmdbConfigurationItem.count
      service_total = CmdbBusinessService.count
      dependency_total = CmdbServiceDependency.count

      active_ci = CmdbConfigurationItem.active.count
      active_services = CmdbBusinessService.active.count
      active_dependencies = CmdbServiceDependency.active.count

      qualified_dependencies = CmdbServiceDependency.active
        .joins(:cmdb_business_service, :cmdb_configuration_item)
        .where(
          cmdb_business_services: { status: "Active" },
          cmdb_configuration_items: { status: "Active" }
        )

      {
        configuration_items: {
          total: ci_total,
          active: active_ci,
          unknown_lifecycle:
            CmdbConfigurationItem.where(status: "Unknown").count,
          unknown_criticality:
            CmdbConfigurationItem.where(criticality: "Unknown").count
        },
        business_services: {
          total: service_total,
          active: active_services,
          planned:
            CmdbBusinessService.where(status: "Planned").count,
          unknown_criticality:
            CmdbBusinessService.where(criticality: "Unknown").count
        },
        service_dependencies: {
          total: dependency_total,
          active: active_dependencies,
          inactive:
            CmdbServiceDependency.where(status: "Inactive").count,
          qualified_operational:
            qualified_dependencies.count,
          qualified_required:
            qualified_dependencies.where(
              dependency_type: "Required"
            ).count
        },
        operational_priority_automation: false,
        read_only: true
      }
    end
  end
end
