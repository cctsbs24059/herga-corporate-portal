module EnterpriseMonitoring
  class Reporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )
    end

    def call(now: Time.current)
      profiles = EnterpriseMonitoringProfile.all

      targets = EnterpriseMonitoringTarget.includes(
        :enterprise_monitoring_profile,
        :cmdb_configuration_item
      )

      health = Hash.new(0)
      covered_ids = []

      targets.each do |target|
        status = Health.current_status(target, now: now)
        health[status] += 1

        if %w[Healthy Degraded Unavailable].include?(status)
          covered_ids << target.cmdb_configuration_item_id
        end
      end

      eligible = CmdbConfigurationItem.where(
        status: %w[Active Unknown],
        retired_at: nil
      )

      eligible_count = eligible.count
      covered_count = eligible.where(id: covered_ids.uniq).count

      assets = InfrastructureAsset.active_assets.availability_eligible

      legacy_health = Hash.new(0)

      assets.each do |asset|
        result = Infrastructure::AvailabilityPolicy.current_results(asset).order(checked_at: :desc, id: :desc).first

        status =
          if result.nil? || result.checked_at > now
            "Unknown"
          elsif result.checked_at < now - 900.seconds
            "Stale"
          else
            Health.connectivity_status(result)
          end

        legacy_health[status] += 1
      end

      {
        generated_at: now,
        profiles: profiles.count,
        active_profiles: profiles.active.count,
        targets: targets.count,
        active_targets: targets.active.count,
        observations: EnterpriseMonitoringObservation.count,
        audit_events: EnterpriseMonitoringEvent.count,
        eligible_configuration_items: eligible_count,
        covered_configuration_items: covered_count,
        coverage_percentage: eligible_count.zero? ? nil :
          (covered_count * 100.0 / eligible_count).round(2),
        health: health,
        legacy_assets: assets.count,
        legacy_health: legacy_health,
        legacy_connectivity_results: InfrastructureConnectivityResult.count,
        legacy_availability_assessments: InfrastructureAvailabilityAssessment.count,
        legacy_monitoring_runs: InfrastructureMonitoringRun.count,
        legacy_unresolved_alerts: Infrastructure::AvailabilityPolicy.current_alerts.unresolved.count
      }
    end
  end
end
