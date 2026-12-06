module EnterpriseMonitoring
  class OperationalReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )
    end

    def call(now: Time.current)
      {
        generated_at: now,
        collectors: EnterpriseMonitoringCollector.count,
        active_collectors: EnterpriseMonitoringCollector.where(active: true).count,
        authorised_collector_targets: EnterpriseCollectorTarget.where(active: true).count,
        collection_executions: EnterpriseCollectionExecution.count,
        executions_last_24_hours: EnterpriseCollectionExecution.where(
          received_at: (now - 24.hours)..now
        ).count,
        telemetry_samples: EnterpriseTelemetrySample.count,
        operational_events: EnterpriseOperationalEvent.count,
        events_by_severity: EnterpriseOperationalEvent.group(:severity).count,
        events_last_24_hours: EnterpriseOperationalEvent.where(
          occurred_at: (now - 24.hours)..now
        ).count,
        alert_rules: EnterpriseAlertRule.count,
        active_alert_rules: EnterpriseAlertRule.where(active: true).count,
        open_alerts: EnterpriseMonitoringAlert.open.count,
        acknowledged_alerts: EnterpriseMonitoringAlert.where(
          status: "Acknowledged"
        ).count,
        resolved_alerts: EnterpriseMonitoringAlert.where(
          status: "Resolved"
        ).count,
        open_alerts_by_severity: EnterpriseMonitoringAlert.open
          .group(:severity).count
      }
    end
  end
end
