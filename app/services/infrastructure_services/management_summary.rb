# frozen_string_literal: true

module InfrastructureServices
  class ManagementSummary
    def call
      {
        assets: InfrastructureAsset.count,
        service_types: InfrastructureServiceType.count,
        service_instances: InfrastructureServiceInstance.count,
        hyperv_hosts: InfrastructureTopologyResource.where(
          resource_type: "HyperVHost"
        ).count,
        virtual_machines: InfrastructureTopologyResource.where(
          resource_type: "VirtualMachine"
        ).count,
        virtual_switches: InfrastructureTopologyResource.where(
          resource_type: "VirtualSwitch"
        ).count,
        topology_resources: InfrastructureTopologyResource.count,
        configuration_resources: InfrastructureConfigurationResource.count,
        service_breakdown: service_breakdown,
        topology_breakdown: InfrastructureTopologyResource
          .group(:resource_type).count.sort.to_h,
        configuration_breakdown: InfrastructureConfigurationResource
          .group(:resource_type).count.sort.to_h,
        discovery_history: discovery_history
      }
    end

    private

    def service_breakdown
      counts = InfrastructureServiceInstance
        .group(:infrastructure_service_type_id).count

      InfrastructureServiceType.order(:category, :name).map do |type|
        {
          name: type.name,
          category: type.category,
          code: type.code,
          count: counts.fetch(type.id, 0)
        }
      end
    end

    def discovery_history
      {
        "Windows service discovery" => InfrastructureServiceDiscoveryRun,
        "Virtualisation discovery" => InfrastructureTopologyRun,
        "Service configuration discovery" => InfrastructureConfigurationRun
      }.map do |label, model|
        {
          label: label,
          total: model.count,
          statuses: model.group(:status).count,
          latest: model.order(created_at: :desc, id: :desc).first
        }
      end
    end
  end
end
