module EnterpriseMonitoring
  class EvidenceFreshness
    def initialize(now: Time.current)
      @now = now
    end

    def self.classify(observed_at:, maximum_age_seconds:, now:)
      return "Missing" if observed_at.nil?
      return "FutureDated" if observed_at > now

      if observed_at < now - maximum_age_seconds.seconds
        "Stale"
      else
        "Current"
      end
    end

    def call
      records = EnterpriseMonitoringTarget
        .includes(
          :enterprise_monitoring_profile,
          :cmdb_configuration_item
        )
        .map do |target|

        profile = target.enterprise_monitoring_profile
        ci = target.cmdb_configuration_item

        eligible =
          target.active? &&
          profile.active? &&
          Health.eligible_ci?(ci)

        observation = eligible ? target.latest_observation : nil

        classification =
          if eligible
            self.class.classify(
              observed_at: observation&.observed_at,
              maximum_age_seconds: profile.maximum_age_seconds,
              now: @now
            )
          else
            "OutsideActiveScope"
          end

        {
          target_id: target.id,
          configuration_item_id: ci.id,
          configuration_item_name: ci.name,
          profile_code: profile.code,
          monitoring_type: profile.monitoring_type,
          classification: classification,
          observed_at: observation&.observed_at,
          maximum_age_seconds: profile.maximum_age_seconds,
          health_status: Health.current_status(
            target,
            now: @now
          )
        }
      end

      counts = records
        .group_by { |record| record[:classification] }
        .transform_values(&:size)

      eligible = records.reject do |record|
        record[:classification] == "OutsideActiveScope"
      end

      current = counts.fetch("Current", 0)

      {
        total_targets: records.size,
        eligible_targets: eligible.size,
        current_targets: current,
        missing_targets: counts.fetch("Missing", 0),
        stale_targets: counts.fetch("Stale", 0),
        future_dated_targets: counts.fetch("FutureDated", 0),
        outside_active_scope:
          counts.fetch("OutsideActiveScope", 0),
        freshness_percentage:
          eligible.empty? ? nil :
            (100.0 * current / eligible.size).round(2),
        targets: records
      }
    end
  end
end
