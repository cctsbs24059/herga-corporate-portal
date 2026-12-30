module EnterpriseMonitoring
  class AutomationReadiness
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def call
      telemetry = TelemetryFreshness.new.call

      active_targets = EnterpriseMonitoringTarget
        .where(active: true)
        .joins(:enterprise_monitoring_profile)
        .where(enterprise_monitoring_profiles: { active: true })
        .includes(:cmdb_configuration_item)
        .count do |target|
          Health.eligible_ci?(target.cmdb_configuration_item)
        end

      policies = EnterpriseEscalationPolicy.active.count

      blockers = []

      blockers << "No active monitoring targets" if active_targets.zero?

      blockers << "No approved escalation policies" if policies.zero?

      if telemetry[:eligible_targets].positive? &&
          telemetry[:current_targets].zero?
        blockers << "No current raw telemetry evidence"
      end

      blockers << "Automatic ITSM incident adapter not enabled"

      {
        generated_at: Time.current,
        active_monitoring_targets: active_targets,
        registered_collectors: EnterpriseMonitoringCollector.count,
        collection_executions: EnterpriseCollectionExecution.count,
        active_escalation_policies: policies,
        pending_escalations:
          EnterpriseEscalationRecord.where(
            status: "PendingReview"
          ).count,
        linked_escalations:
          EnterpriseEscalationRecord.where(
            status: "Linked"
          ).count,
        escalation_audit_events: EnterpriseEscalationEvent.count,
        telemetry_freshness: telemetry,
        automatic_incident_creation: false,
        ready_for_unattended_automation: false,
        blockers: blockers
      }
    end
  end
end
