module EnterpriseMonitoring
  class EnterpriseCorrelation
    OPEN_STATUSES = %w[Active Acknowledged].freeze

    def initialize(now: Time.current)
      @now = now
    end

    def call
      maintenance = MaintenanceAwareness.new(now: @now)
      maintenance_cache = {}

      records = EnterpriseMonitoringAlert
        .where(status: OPEN_STATUSES)
        .includes(
          enterprise_alert_rule: :enterprise_monitoring_target
        )
        .map do |alert|

        rule = alert.enterprise_alert_rule
        target = rule.enterprise_monitoring_target
        ci = target.cmdb_configuration_item

        assessment = maintenance_cache[ci.id] ||=
          maintenance.call(configuration_item_id: ci.id)

        eligible = ci.retired_at.nil? &&
          ci.status != "Retired" &&
          target.active? &&
          rule.active?

        disposition =
          if !eligible
            "InactiveScope"
          elsif assessment[:maintenance_active]
            "MaintenanceSuppressed"
          else
            "Actionable"
          end

        {
          alert_id: alert.id,
          alert_rule_id: rule.id,
          monitoring_target_id: target.id,
          configuration_item_id: ci.id,
          configuration_item_name: ci.name,
          severity: alert.severity,
          alert_status: alert.status,
          disposition: disposition,
          maintenance_change_ids:
            assessment[:change_request_ids]
        }
      end

      actionable = records.select do |record|
        record[:disposition] == "Actionable"
      end

      groups = actionable
        .group_by { |record| record[:configuration_item_id] }
        .map do |ci_id, alerts|
          {
            configuration_item_id: ci_id,
            configuration_item_name:
              alerts.first[:configuration_item_name],
            alert_count: alerts.size,
            alert_ids: alerts.map { |alert| alert[:alert_id] }.sort,
            severities: alerts.map { |alert| alert[:severity] }.uniq,
            escalation_recommended: alerts.any? do |alert|
              %w[Critical High].include?(alert[:severity])
            end
          }
        end

      impact = ServiceImpact.new.call(
        configuration_item_ids:
          actionable.map { |record| record[:configuration_item_id] }
      )

      {
        generated_at: @now,
        open_alerts: records.size,
        actionable_alerts: actionable.size,
        maintenance_suppressed_alerts: records.count do |record|
          record[:disposition] == "MaintenanceSuppressed"
        end,
        inactive_scope_alerts: records.count do |record|
          record[:disposition] == "InactiveScope"
        end,
        correlated_configuration_items: groups.size,
        escalation_candidates: groups.count do |group|
          group[:escalation_recommended]
        end,
        affected_business_services:
          impact[:affected_business_services],
        business_service_impact: impact[:services],
        correlation_groups: groups,
        alert_details: records
      }
    end
  end
end
