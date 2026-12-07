module Cmdb
  class ResourceCollectorAuthorization
    class AuthorizationError < StandardError; end

    def initialize(actor:, roles:)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise AuthorizationError, "PortalAdministratorRequired"
      end
    end

    def call(collector_code:, target_id:)
      collector = EnterpriseMonitoringCollector.find_by!(
        code: collector_code
      )

      unless collector.active &&
             collector.approved_at.present? &&
             collector.approved_by_id.present? &&
             collector.registered_by_id.present? &&
             collector.registered_by_id != collector.approved_by_id
        raise AuthorizationError, "CollectorNotApproved"
      end

      unless %w[Windows HyperV].include?(collector.platform)
        raise AuthorizationError, "UnsupportedCollectorPlatform"
      end

      target = EnterpriseMonitoringTarget.find(target_id)

      unless target.active
        raise AuthorizationError, "InactiveMonitoringTarget"
      end

      profile = EnterpriseMonitoringProfile.find(
        target.enterprise_monitoring_profile_id
      )

      unless profile.active &&
             profile.monitoring_type == "Telemetry" &&
             profile.approved_at.present? &&
             profile.approved_by_id.present? &&
             profile.registered_by_id.present? &&
             profile.registered_by_id != profile.approved_by_id
        raise AuthorizationError, "MonitoringProfileNotApproved"
      end

      expected_profile = {
        "Windows" => "WINDOWS-ENTERPRISE",
        "HyperV" => "HYPERV-ENTERPRISE"
      }.fetch(collector.platform)

      unless profile.code == expected_profile
        raise AuthorizationError, "CollectorProfileMismatch"
      end

      scope = EnterpriseCollectorTarget.find_by(
        enterprise_monitoring_collector_id: collector.id,
        enterprise_monitoring_target_id: target.id,
        active: true
      )

      unless scope
        raise AuthorizationError, "CollectorTargetNotAuthorised"
      end

      item = CmdbConfigurationItem.find(
        target.cmdb_configuration_item_id
      )

      unless %w[Active Unknown].include?(item.status)
        raise AuthorizationError, "TargetLifecycleIneligible"
      end

      {
        collector_id: collector.id,
        collector_code: collector.code,
        platform: collector.platform,
        target_id: target.id,
        configuration_item_id: item.id,
        profile_code: profile.code,
        collector_scope_verified: true,
        dependent_resource_scope_verified: false,
        automatic_activation_authorised: false
      }
    end
  end
end
