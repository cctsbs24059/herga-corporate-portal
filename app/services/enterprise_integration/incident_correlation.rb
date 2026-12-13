# frozen_string_literal: true

module EnterpriseIntegration
  class IncidentCorrelation
    SAMPLE_LIMIT = 100
    TICKET_LIMIT = 100

    def self.call
      new.call
    end

    def call
      governance = EnterpriseMonitoringEvent
        .group(:action).count

      operational = EnterpriseOperationalEvent
        .order(id: :desc)
        .limit(SAMPLE_LIMIT)
        .map { |event| assess_operational_event(event) }

      alerts = EnterpriseMonitoringAlert
        .order(id: :desc)
        .limit(SAMPLE_LIMIT)
        .map { |alert| assess_alert(alert) }

      decisions = operational + alerts

      {
        policy_version: IncidentPolicy::VERSION,
        governance_event_count: governance.values.sum,
        governance_actions: governance,
        governance_events_excluded: governance.values.sum,
        operational_event_count: EnterpriseOperationalEvent.count,
        monitoring_alert_count: EnterpriseMonitoringAlert.count,
        escalation_record_count: EnterpriseEscalationRecord.count,
        itsm_incident_count: ItsmIncident.count,
        itsm_ticket_count: ItsmTicket.count,
        assessed_records: decisions.length,
        decision_distribution: decisions.group_by {
          |item| item[:decision]
        }.transform_values(&:length),
        decisions: decisions,
        sample_limit_per_source: SAMPLE_LIMIT,
        automatic_incident_creation: false,
        automatic_incident_correlation: false,
        read_only: true,
        qualifications: [
          "Governance events are excluded from incident eligibility.",
          "Related tickets are candidates, not proven duplicates.",
          "Alert identity requires registered escalation evidence.",
          "Severity-based proposals require human review.",
          "Historical evidence is not modified.",
          "No permanent incident correlation is established."
        ]
      }
    end

    def assess_operational_event(event)
      unless event.is_a?(EnterpriseOperationalEvent)
        raise ArgumentError, "Unsupported operational event"
      end

      ci = event.enterprise_monitoring_target
        &.cmdb_configuration_item

      assess(
        record: event,
        source_kind: "OperationalEvent",
        ci_id: ci&.id
      )
    end

    def assess_alert(alert)
      unless alert.is_a?(EnterpriseMonitoringAlert)
        raise ArgumentError, "Unsupported monitoring alert"
      end

      escalations = EnterpriseEscalationRecord.where(
        enterprise_monitoring_alert_id: alert.id
      )

      ci_ids = escalations
        .where.not(cmdb_configuration_item_id: nil)
        .distinct
        .limit(2)
        .pluck(:cmdb_configuration_item_id)

      ci_id = ci_ids.one? ? ci_ids.first : nil

      assess(
        record: alert,
        source_kind: "MonitoringAlert",
        ci_id: ci_id,
        escalation_ticket_ids: escalations
          .where.not(itsm_ticket_id: nil)
          .distinct
          .order(:itsm_ticket_id)
          .limit(TICKET_LIMIT)
          .pluck(:itsm_ticket_id)
      ).merge(
        ambiguous_alert_identity: ci_ids.length > 1
      )
    end

    private

    def attribute(record, *names)
      name = names.find do |candidate|
        record.has_attribute?(candidate)
      end

      name ? record[name] : nil
    end

    def assess(
      record:,
      source_kind:,
      ci_id:,
      escalation_ticket_ids: []
    )
      candidate_ids = if ci_id
        direct = ItsmTicketCi.where(
          cmdb_configuration_item_id: ci_id
        ).select(:itsm_ticket_id)

        escalation = EnterpriseEscalationRecord.where(
          cmdb_configuration_item_id: ci_id
        ).select(:itsm_ticket_id)

        ItsmTicket.where(id: direct)
          .or(ItsmTicket.where(id: escalation))
          .order(:id)
          .limit(TICKET_LIMIT)
          .pluck(:id)
      else
        []
      end

      severity = attribute(record, "severity")
      state = attribute(record, "status", "state")

      result = IncidentPolicy.call(
        source_kind: source_kind,
        severity: severity,
        state: state,
        configuration_item_id: ci_id,
        candidate_ticket_ids: candidate_ids,
        existing_escalation_ticket_ids:
          escalation_ticket_ids
      )

      result.merge(
        source_kind: source_kind,
        source_record_id: record.id,
        configuration_item_id: ci_id,
        severity: severity,
        source_state: state,
        candidate_scope: "CI and escalation relationships",
        candidate_limit: TICKET_LIMIT
      )
    end
  end
end
