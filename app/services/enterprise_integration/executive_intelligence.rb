# frozen_string_literal: true

module EnterpriseIntegration
  class ExecutiveIntelligence
    def self.call(dashboard:)
      new.call(dashboard: dashboard)
    end

    def call(dashboard:)
      command = dashboard.fetch(:operational_command_centre)
      grc = dashboard.fetch(:grc_intelligence)
      readiness = dashboard.fetch(:impact_readiness)
      identity = dashboard.fetch(:source_identity)
      workflow = dashboard.fetch(:workflow_intelligence)

      [ dashboard, command, grc, readiness, identity, workflow ].each do |source|
        unless source.fetch(:read_only) == true
          raise ArgumentError, "Unapproved executive reporting source"
        end
      end

      estate = command.fetch(:estate)
      governance = grc.fetch(:populations)

      indicators = strategic_indicators(
        command: command,
        readiness: readiness,
        grc: grc
      )

      attention = command.fetch(:management_attention)

      {
        generated_at: dashboard.fetch(:generated_at),
        policy_version: ExecutiveIndicatorPolicy::VERSION,
        reporting_scope: "EnterpriseManagementAdvisory",
        estate: estate.dup,
        strategic_indicators: indicators,
        strategic_indicator_count: indicators.size,
        service_readiness: readiness,
        source_identity: {
          eligible: identity.fetch(:eligible),
          resolved: identity.fetch(:resolved),
          unresolved: identity.fetch(:unresolved)
        },
        operational_populations: population_summary(
          estate,
          %i[
            monitoring_targets
            monitoring_events
            operational_events
            monitoring_alerts
            collection_executions
            escalation_records
            itsm_tickets
            incidents
            problems
            change_requests
          ]
        ),
        governance_populations: population_summary(
          governance,
          %w[
            GrcRisk
            GrcRiskAssessment
            GrcRiskTreatment
            GrcRiskAcceptance
            GrcControl
            GrcControlAssessment
            GrcControlTest
            GrcAssuranceReview
            GrcFinding
            GrcRemediationAction
            CyberSecurityBaseline
            CyberComplianceRule
            CyberComplianceRun
            CyberComplianceResult
            CyberFinding
            CyberIncident
          ]
        ),
        workflow_totals: workflow.fetch(:totals),
        assurance: {
          enterprise_availability:
            command.fetch(:enterprise_availability),
          actual_business_disruption:
            command.fetch(:actual_business_disruption),
          risk_appetite_compliance:
            grc.fetch(:enterprise_risk_appetite_compliance),
          control_effectiveness:
            grc.fetch(:enterprise_control_effectiveness),
          cybersecurity_compliance:
            grc.fetch(:enterprise_cyber_compliance),
          control_testing_assurance:
            grc.fetch(:assurance_state)
        },
        management_attention: attention,
        management_attention_categories: attention.size,
        navigation: (
          command.fetch(:navigation) + grc.fetch(:navigation)
        ).uniq { |item| item.fetch(:path) },
        enterprise_health_score: nil,
        automatic_priority_assignment: false,
        automatic_remediation: false,
        automatic_risk_acceptance: false,
        automatic_control_certification: false,
        automatic_compliance_certification: false,
        operational_mutation_authorised: false,
        read_only: true,
        qualifications: [
          "Coverage measures registered evidence, not operational health.",
          "Zero registered records does not establish absence of risk.",
          "Unknown criticality requires accountable owner review.",
          "Lifecycle activation requires approved supporting evidence.",
          "Management attention categories may overlap.",
          "No composite enterprise health score has been assigned.",
          "No operational or governance decisions are automated."
        ]
      }
    end

    private

    def population_summary(source, keys)
      keys.to_h do |key|
        [
          key,
          ExecutiveIndicatorPolicy.population(source.fetch(key))
        ]
      end
    end

    def indicator(domain, label, total, covered)
      ExecutiveIndicatorPolicy.coverage(
        domain: domain,
        label: label,
        total: total,
        covered: covered
      )
    end

    def strategic_indicators(command:, readiness:, grc:)
      ci = readiness.fetch(:configuration_items)
      services = readiness.fetch(:business_services)
      dependencies = readiness.fetch(:service_dependencies)

      indicators = command.fetch(:coverage).map do |metric|
        indicator(
          metric.fetch(:domain),
          metric.fetch(:label),
          metric.fetch(:total),
          metric.fetch(:covered)
        )
      end

      indicators += [
        indicator(
          "CMDB",
          "Active configuration items",
          ci.fetch(:total),
          ci.fetch(:active)
        ),
        indicator(
          "CMDB",
          "Configuration items with known lifecycle",
          ci.fetch(:total),
          ci.fetch(:total) - ci.fetch(:unknown_lifecycle)
        ),
        indicator(
          "CMDB",
          "Configuration items with known criticality",
          ci.fetch(:total),
          ci.fetch(:total) - ci.fetch(:unknown_criticality)
        ),
        indicator(
          "Business Services",
          "Active business services",
          services.fetch(:total),
          services.fetch(:active)
        ),
        indicator(
          "Business Services",
          "Business services with known criticality",
          services.fetch(:total),
          services.fetch(:total) -
            services.fetch(:unknown_criticality)
        ),
        indicator(
          "Business Services",
          "Active service dependencies",
          dependencies.fetch(:total),
          dependencies.fetch(:active)
        ),
        indicator(
          "Business Services",
          "Qualified operational dependencies",
          dependencies.fetch(:total),
          dependencies.fetch(:qualified_operational)
        )
      ]

      {
        "Risk Management" => :risk_coverage,
        "Control Assurance" => :control_coverage,
        "Cybersecurity" => :cybersecurity_coverage
      }.each do |domain, key|
        grc.fetch(key).each do |metric|
          indicators << indicator(
            domain,
            metric.fetch(:label),
            metric.fetch(:total),
            metric.fetch(:covered)
          )
        end
      end

      indicators
    end
  end
end
