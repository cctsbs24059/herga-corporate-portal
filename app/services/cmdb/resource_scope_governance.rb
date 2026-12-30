module Cmdb
  class ResourceScopeGovernance
    class ScopeError < StandardError; end

    def initialize(actor:, roles:)
      GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).any? do |role|
        %w[portal_admin infrastructure_admin].include?(role)
      end
        raise ScopeError, "ResourceScopeManagementDenied"
      end

      @actor = actor
      @roles = Array(roles).map(&:to_s)
    end

    def register!(
      collector_target_id:,
      source_reference_id:,
      rationale:
    )
      GovernanceAudit.validate_rationale!(rationale)

      ApplicationRecord.transaction do
        binding = EnterpriseCollectorTarget.lock.find(
          collector_target_id
        )

        reference = CmdbSourceReference.lock.find(
          source_reference_id
        )

        item = CmdbConfigurationItem.lock.find(
          reference.cmdb_configuration_item_id
        )

        verify_binding!(
          binding: binding,
          item: item,
          reference: reference
        )

        scope = CmdbResourceCollectorScope.create!(
          enterprise_collector_target: binding,
          cmdb_configuration_item: item,
          cmdb_source_reference: reference,
          registered_by: @actor,
          status: "Pending",
          rationale: rationale
        )

        scope
      end
    end

    def approve!(scope_id:, rationale:)
      require_portal_admin!
      GovernanceAudit.validate_rationale!(rationale)

      ApplicationRecord.transaction do
        scope = CmdbResourceCollectorScope.lock.find(scope_id)

        unless scope.status == "Pending"
          raise ScopeError, "ScopeNotPending"
        end

        if scope.registered_by_id == @actor.id
          raise ScopeError, "IndependentApprovalRequired"
        end

        verify_binding!(
          binding: scope.enterprise_collector_target,
          item: scope.cmdb_configuration_item,
          reference: scope.cmdb_source_reference
        )

        scope.update!(
          status: "Active",
          approved_by: @actor,
          approved_at: Time.current,
          rationale: rationale
        )

        scope
      end
    end

    def revoke!(scope_id:, rationale:)
      require_portal_admin!
      GovernanceAudit.validate_rationale!(rationale)

      ApplicationRecord.transaction do
        scope = CmdbResourceCollectorScope.lock.find(scope_id)

        unless scope.status == "Active"
          raise ScopeError, "ScopeNotActive"
        end

        scope.update!(
          status: "Revoked",
          revoked_at: Time.current,
          rationale: rationale
        )

        scope
      end
    end

    def verify_binding!(binding:, item:, reference:)
      unless binding.active
        raise ScopeError, "CollectorTargetInactive"
      end

      collector = EnterpriseMonitoringCollector.find(
        binding.enterprise_monitoring_collector_id
      )

      target = EnterpriseMonitoringTarget.find(
        binding.enterprise_monitoring_target_id
      )

      profile = EnterpriseMonitoringProfile.find(
        target.enterprise_monitoring_profile_id
      )

      expected_profile = {
        "Windows" => "WINDOWS-ENTERPRISE",
        "HyperV" => "HYPERV-ENTERPRISE"
      }[collector.platform]

      unless collector.active &&
             collector.approved_at.present? &&
             collector.approved_by_id.present? &&
             collector.registered_by_id != collector.approved_by_id &&
             target.active &&
             profile.active &&
             profile.approved_at.present? &&
             profile.approved_by_id.present? &&
             profile.registered_by_id != profile.approved_by_id &&
             profile.monitoring_type == "Telemetry" &&
             expected_profile.present? &&
             profile.code == expected_profile

        raise ScopeError, "CollectorBindingNotApproved"
      end

      unless %w[Unknown Active].include?(item.status)
        raise ScopeError, "ResourceLifecycleIneligible"
      end

      unless reference.cmdb_configuration_item_id == item.id
        raise ScopeError, "SourceReferenceMismatch"
      end

      identity = SourceIdentityVerification.new.call(
        configuration_item: item,
        reference: reference
      )

      unless identity[:source_identity_verified] == true
        raise ScopeError, "ResourceIdentityUnverified"
      end

      record = reference.source_record

      unless record &&
             record.respond_to?(:infrastructure_asset_id)
        raise ScopeError, "UnsupportedResourceScope"
      end

      allowed_types = {
        "Windows" => %w[
          InfrastructureServiceInstance
          InfrastructureConfigurationResource
        ],
        "HyperV" => %w[
          InfrastructureTopologyResource
        ]
      }

      unless allowed_types.fetch(collector.platform).include?(
        record.class.name
      )
        raise ScopeError, "ResourcePlatformMismatch"
      end

      host = CmdbConfigurationItem.find(
        target.cmdb_configuration_item_id
      )

      unless host.status == "Active"
        raise ScopeError, "InfrastructureHostNotActive"
      end

      host_references = CmdbSourceReference.where(
        cmdb_configuration_item_id: host.id,
        source_record_type: "InfrastructureAsset",
        status: "Active"
      )

      matching = host_references.select do |host_reference|
        verification = SourceIdentityVerification.new.call(
          configuration_item: host,
          reference: host_reference
        )

        verification[:source_identity_verified] == true &&
          host_reference.source_record_id.to_s ==
            record.infrastructure_asset_id.to_s
      end

      unless matching.size == 1
        raise ScopeError, "ResourceHostBindingMismatch"
      end

      true
    end

    private

    def require_portal_admin!
      unless @roles.include?("portal_admin")
        raise ScopeError, "PortalAdministratorRequired"
      end
    end
  end
end
