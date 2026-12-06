module EnterpriseMonitoring
  class TelemetryFreshness
    def initialize(now: Time.current)
      @now = now
    end

    def call
      targets = EnterpriseMonitoringTarget
        .where(active: true)
        .joins(:enterprise_monitoring_profile)
        .where(
          enterprise_monitoring_profiles: {
            active: true,
            monitoring_type: "Telemetry"
          }
        )
        .includes(
          :enterprise_monitoring_profile,
          :cmdb_configuration_item
        )
        .select do |target|
          Health.eligible_ci?(target.cmdb_configuration_item)
        end

      latest = EnterpriseTelemetrySample
        .where(enterprise_monitoring_target_id: targets.map(&:id))
        .group(:enterprise_monitoring_target_id)
        .maximum(:observed_at)

      records = targets.map do |target|
        observed_at = latest[target.id]

        classification = EvidenceFreshness.classify(
          observed_at: observed_at,
          maximum_age_seconds:
            target.enterprise_monitoring_profile.maximum_age_seconds,
          now: @now
        )

        {
          target_id: target.id,
          configuration_item_id: target.cmdb_configuration_item_id,
          configuration_item_name: target.cmdb_configuration_item.name,
          profile_code: target.enterprise_monitoring_profile.code,
          observed_at: observed_at,
          classification: classification
        }
      end

      counts = records
        .group_by { |record| record[:classification] }
        .transform_values(&:size)

      {
        eligible_targets: records.size,
        current_targets: counts.fetch("Current", 0),
        stale_targets: counts.fetch("Stale", 0),
        missing_targets: counts.fetch("Missing", 0),
        future_dated_targets: counts.fetch("FutureDated", 0),
        targets: records
      }
    end
  end
end
