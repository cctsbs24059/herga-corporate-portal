module EnterpriseMonitoring
  class Health
    def self.eligible_ci?(ci)
      ci.present? &&
        ci.retired_at.nil? &&
        %w[Active Unknown].include?(ci.status)
    end

    def self.connectivity_status(result)
      return "Unknown" unless result
      return "Unknown" unless result.dns_status == "Resolved"

      case result.icmp_status
      when "Reachable"
        "Healthy"
      when "Unreachable"
        "Unavailable"
      else
        "Unknown"
      end
    end

    def self.availability_status(result)
      return "Unknown" unless result

      case result.assessment_status
      when "MeetsThreshold"
        "Healthy"
      when "BelowThreshold"
        "Degraded"
      else
        "Unknown"
      end
    end

    def self.legacy_availability_eligible?(profile, ci)
      return true unless %w[Connectivity Availability].include?(profile.monitoring_type)
      refs = CmdbSourceReference.where(cmdb_configuration_item_id: ci.id,
        source_system: "Infrastructure", source_record_type: "InfrastructureAsset",
        status: "Active").limit(2).to_a
      return false unless refs.one?

      InfrastructureAsset.availability_eligible.where(id: refs.first.source_record_id, status: "Active").exists?
    end

    def self.current_status(target, now: Time.current)
      return "Disabled" unless target.active? &&
        target.enterprise_monitoring_profile.active?

      return "Ineligible" unless
        eligible_ci?(target.cmdb_configuration_item)

      return "Ineligible" unless legacy_availability_eligible?(target.enterprise_monitoring_profile, target.cmdb_configuration_item)

      observation = target.latest_observation

      return "Unknown" unless observation
      return "Unknown" if observation.observed_at > now

      age = target.enterprise_monitoring_profile.maximum_age_seconds

      return "Stale" if observation.observed_at < now - age.seconds

      observation.health_status
    end
  end
end
