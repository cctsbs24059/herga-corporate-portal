# frozen_string_literal: true

module EnterpriseIntegration
  class Dashboard
    METRICS = {
      monitoring_target_identity:
        "Monitoring target identity",
      monitoring_event_identity:
        "Monitoring event identity",
      operational_event_identity:
        "Operational event identity",
      configuration_item_source_coverage:
        "Configuration item source coverage",
      business_service_relationship_coverage:
        "Direct business service relationships",
      escalation_ticket_coverage:
        "Escalation ticket relationships"
    }.freeze

    EXPLORER_TYPES = {
      "monitoring_event" => "Monitoring event",
      "operational_event" => "Operational event",
      "configuration_item" => "Configuration item"
    }.freeze

    def self.call
      dashboard = new.call.merge(
        dependency_coverage: DependencyCoverage.call
      )

      grc = GrcIntelligence.call

      command = OperationalCommandCentre.call(dashboard: dashboard)

      attention = command.fetch(:management_attention) +
        grc.fetch(:management_attention)

      command = command.merge(
        management_attention: attention,
        management_attention_categories: attention.size
      )

      dashboard.merge(
        operational_command_centre: command,
        grc_intelligence: grc
      )
    end

    def call
      coverage = Coverage.call

      {
        generated_at: coverage.fetch(:generated_at),
        metrics: METRICS.map do |key, label|
          coverage.fetch(key).merge(
            key: key,
            label: label
          )
        end,
        source_identity: SourceIdentity.call,
        workflow_intelligence: WorkflowIntelligence.call,
        incident_correlation: IncidentCorrelation.call,
        change_ticket_relationships:
          coverage.fetch(:change_ticket_relationships),
        qualifications: coverage.fetch(:qualifications) + [
          "Source existence does not prove current availability.",
          "Inactive references are excluded from active source coverage.",
          "Registered source identity does not establish semantic identity.",
          "No incidents or changes are created by this dashboard."
        ],
        read_only: true
      }
    end

    def self.context(kind, identifier)
      unless EXPLORER_TYPES.key?(kind)
        raise ArgumentError, "Unsupported context type"
      end

      unless identifier.to_s.match?(/\A[1-9][0-9]{0,18}\z/) &&
             identifier.to_i <= 9_223_372_036_854_775_807

        raise ArgumentError, "Invalid record identifier"
      end

      id = identifier.to_i

      context = case kind
      when "monitoring_event"
        OperationalContext.for_monitoring_event(id)
      when "operational_event"
        OperationalContext.for_operational_event(id)
      when "configuration_item"
        OperationalContext.for_configuration_item(id)
      end

      ci_id = context.dig(:configuration_item, :id)

      context.merge(
        source_identity: ci_id ?
          SourceIdentity.for_configuration_item(ci_id) : nil,
        context_type: kind
      )
    end
  end
end
