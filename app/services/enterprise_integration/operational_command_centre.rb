module EnterpriseIntegration
  class OperationalCommandCentre
    ESTATE_MODELS = {
      infrastructure_assets: "InfrastructureAsset",
      directory_forests: "DirectoryForest",
      directory_domains: "DirectoryDomain",
      directory_controllers: "DirectoryDomainController",
      configuration_items: "CmdbConfigurationItem",
      configuration_relationships: "CmdbRelationship",
      business_services: "CmdbBusinessService",
      monitoring_targets: "EnterpriseMonitoringTarget",
      monitoring_events: "EnterpriseMonitoringEvent",
      operational_events: "EnterpriseOperationalEvent",
      monitoring_alerts: "EnterpriseMonitoringAlert",
      collection_executions: "EnterpriseCollectionExecution",
      escalation_records: "EnterpriseEscalationRecord",
      itsm_tickets: "ItsmTicket",
      incidents: "ItsmIncident",
      problems: "ItsmProblem",
      change_requests: "ChangeRequest"
    }.freeze

    NAVIGATION = {
      enterprise_infrastructure_path: "Enterprise Infrastructure",
      enterprise_integration_path: "Enterprise Integration Centre",
      enterprise_monitoring_path: "Enterprise Monitoring",
      enterprise_itsm_path: "IT Service Management",
      enterprise_problems_path: "Problem Management",
      enterprise_changes_path: "Change Management",
      enterprise_cmdb_path: "Configuration Management",
      enterprise_cyber_incidents_path: "Cybersecurity Incidents"
    }.freeze

    def self.call(dashboard:)
      new.call(dashboard: dashboard)
    end

    def call(dashboard:)
      estate = ESTATE_MODELS.to_h do |key, name|
        [ key, name.constantize.count ]
      end

      coverage = coverage_indicators(dashboard)

      lifecycle = {
        configuration_items: CmdbConfigurationItem.group(:status).count,
        configuration_criticality:
          CmdbConfigurationItem.group(:criticality).count,
        business_services: CmdbBusinessService.group(:status).count,
        business_service_criticality:
          CmdbBusinessService.group(:criticality).count,
        service_dependencies:
          CmdbServiceDependency.group(:status).count
      }

      attention = attention_register(
        dashboard: dashboard,
        coverage: coverage,
        lifecycle: lifecycle
      )

      {
        generated_at: Time.current.iso8601,
        policy_version: AttentionPolicy::VERSION,
        estate: estate,
        coverage: coverage,
        lifecycle: lifecycle,
        management_attention: attention,
        management_attention_categories: attention.size,
        workflow_population: {
          incidents: AttentionPolicy.population(estate[:incidents]),
          problems: AttentionPolicy.population(estate[:problems]),
          changes: AttentionPolicy.population(estate[:change_requests])
        },
        navigation: navigation,
        enterprise_availability: "NotEstablished",
        actual_business_disruption: "NotEstablished",
        automatic_remediation: false,
        automatic_priority_assignment: false,
        operational_mutation_authorised: false,
        read_only: true,
        qualifications: [
          "Inventory and relationship coverage do not establish availability.",
          "Unknown lifecycle or criticality requires governance review.",
          "Management attention categories may overlap and must not be summed as unique affected assets.",
          "Zero registered incidents does not establish a healthy estate.",
          "No automated remediation or operational state transition is enabled."
        ]
      }
    end

    def coverage_indicators(dashboard)
      indicators = dashboard.fetch(:metrics).map do |metric|
        AttentionPolicy.coverage(
          domain: "Enterprise Integration",
          label: metric.fetch(:label),
          total: metric.fetch(:total),
          covered: metric.fetch(:resolved)
        )
      end

      identity = dashboard.fetch(:source_identity)

      indicators << AttentionPolicy.coverage(
        domain: "Source Identity",
        label: "Eligible source record resolution",
        total: identity.fetch(:eligible),
        covered: identity.fetch(:resolved)
      )

      dependencies = dashboard.fetch(:dependency_coverage)

      indicators << AttentionPolicy.coverage(
        domain: "CMDB",
        label: "Configuration item relationship coverage",
        total: dependencies.fetch(:configuration_items),
        covered: dependencies.fetch(:connected_configuration_items)
      )

      indicators
    end

    def attention_register(dashboard:, coverage:, lifecycle:)
      reviews = coverage.filter_map do |metric|
        AttentionPolicy.review(
          domain: metric.fetch(:domain),
          title: metric.fetch(:label),
          count: metric.fetch(:uncovered),
          rationale: "Registered evidence or relationship coverage is incomplete."
        )
      end

      reviews << AttentionPolicy.review(
        domain: "CMDB",
        title: "Unknown configuration item lifecycle",
        count: lifecycle.fetch(:configuration_items).fetch("Unknown", 0),
        rationale: "Lifecycle status requires evidence-bound review."
      )

      reviews << AttentionPolicy.review(
        domain: "CMDB",
        title: "Unknown configuration item criticality",
        count: lifecycle.fetch(:configuration_criticality).fetch("Unknown", 0),
        rationale: "Business criticality has not been established."
      )

      reviews << AttentionPolicy.review(
        domain: "Business Services",
        title: "Planned business services",
        count: lifecycle.fetch(:business_services).fetch("Planned", 0),
        rationale: "Service activation requires approved readiness evidence."
      )

      reviews << AttentionPolicy.review(
        domain: "Business Services",
        title: "Unknown business service criticality",
        count: lifecycle.fetch(:business_service_criticality).fetch("Unknown", 0),
        rationale: "Service criticality requires business owner review."
      )

      reviews << AttentionPolicy.review(
        domain: "Business Services",
        title: "Inactive service dependencies",
        count: lifecycle.fetch(:service_dependencies).fetch("Inactive", 0),
        rationale: "Registered dependencies are not necessarily operational."
      )

      workflow = dashboard.fetch(:workflow_intelligence)

      reviews << AttentionPolicy.review(
        domain: "ITSM",
        title: "Recurring incident candidates",
        count: workflow.fetch(:totals).fetch(:recurrence_candidates),
        rationale: "Shared configuration items require problem investigation."
      )

      reviews.compact.sort_by do |item|
        [ item.fetch(:domain), item.fetch(:title) ]
      end
    end

    private

    def navigation
      helpers = Rails.application.routes.url_helpers

      NAVIGATION.filter_map do |helper, label|
        next unless helpers.respond_to?(helper)

        begin
          { label: label, path: helpers.public_send(helper) }
        rescue ActionController::UrlGenerationError, ArgumentError
          nil
        end
      end
    end
  end
end
