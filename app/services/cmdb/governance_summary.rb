module Cmdb
  class GovernanceSummary
    def self.call
      items = CmdbConfigurationItem.where.not(status: "Retired")

      services = CmdbBusinessService.all.to_a

      {
        configuration_items: CmdbConfigurationItem.count,
        nonretired_configuration_items: items.count,

        ci_lifecycle:
          CmdbConfigurationItem.group(:status).count,

        ci_criticality:
          CmdbConfigurationItem.group(:criticality).count,

        ci_environment:
          CmdbConfigurationItem.group(:environment).count,

        ci_management_source:
          CmdbConfigurationItem.group(:management_source).count,

        cis_without_owner:
          items.where("owner IS NULL OR BTRIM(owner) = ''").count,

        cis_without_support_group:
          items.where(
            "support_group IS NULL OR BTRIM(support_group) = ''"
          ).count,

        cis_with_unknown_criticality:
          items.where(criticality: "Unknown").count,

        cis_with_unknown_environment:
          items.where(environment: "Unknown").count,

        business_services: services.size,

        service_lifecycle:
          CmdbBusinessService.group(:status).count,

        service_dependency_lifecycle:
          CmdbServiceDependency.group(:status).count,

        service_activation_readiness:
          services.map do |service|
            {
              service_identifier: service.service_identifier,
              name: service.name,
              status: service.status,
              gaps: BusinessServiceGovernance.activation_gaps(service)
            }
          end,

        governance_events: CmdbGovernanceEvent.count,

        governance_actions:
          CmdbGovernanceEvent.group(:action).count
      }
    end

    def self.print_result(result)
      result.except(:service_activation_readiness).each do |key, value|
        puts "#{key}: #{value}"
      end

      puts
      puts "BUSINESS SERVICE ACTIVATION READINESS"
      puts "-" * 60

      result.fetch(:service_activation_readiness).each do |service|
        puts [
          service.fetch(:service_identifier),
          service.fetch(:status),
          "Gaps=#{service.fetch(:gaps).join(', ')}"
        ].join(" | ")
      end
    end
  end
end
