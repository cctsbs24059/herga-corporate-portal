module Cmdb
  class LifecycleEnforcement
    VERSION = "1.0".freeze

    class EnforcementError < StandardError; end

    def initialize(actor:, roles:)
      @actor = actor
      @roles = Array(roles).map(&:to_s)

      GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )
    end

    def verify_activation!(item:)
      unless @roles.include?("portal_admin")
        raise EnforcementError,
              "Portal administrator required for activation"
      end

      # Manually registered CIs retain their administrative
      # lifecycle workflow. Discovered CIs require evidence.
      if item.management_source == "Manual" &&
         item.canonical_key.to_s.start_with?("manual:") &&
         !CmdbSourceReference.where(
           cmdb_configuration_item_id: item.id
         ).exists?

        return {
          eligible: true,
          classification: "ManualAdministrativeReview",
          automatic_activation_authorised: false
        }
      end

      references = CmdbSourceReference.where(
        cmdb_configuration_item_id: item.id,
        status: "Active"
      )

      if references.where(
        source_record_type: "InfrastructureAsset"
      ).exists?

        rows = MicrosoftLifecycleVerification.new(
          actor: @actor,
          roles: @roles
        ).call(configuration_item_ids: [ item.id ])

        if rows.size == 1 &&
           rows.first[:configuration_item_id] == item.id &&
           rows.first[:eligible] == true

          return {
            eligible: true,
            classification: "VerifiedInfrastructureEvidence",
            review_digest: rows.first[:review_digest],
            automatic_activation_authorised: false
          }
        end
      end

      scopes = CmdbResourceCollectorScope.active.where(
        cmdb_configuration_item_id: item.id
      )

      if scopes.exists?
        report = AuthenticatedResourceAssurance.new(
          actor: @actor,
          roles: @roles
        ).call

        rows = report.fetch(:resources).select do |row|
          row[:configuration_item_id] == item.id
        end

        if rows.any? &&
           rows.size == scopes.count &&
           rows.all? do |row|
             row[:eligible_for_activation_review] == true
           end

          return {
            eligible: true,
            classification: "VerifiedResourceEvidence",
            scope_ids: rows.map { |row| row[:scope_id] },
            observed_at: rows.map { |row| row[:observed_at] },
            automatic_activation_authorised: false
          }
        end
      end

      raise EnforcementError,
            "Activation blocked: current verified evidence required"
    end

    def verify_dependency!(item:, service:)
      unless @roles.include?("portal_admin")
        raise EnforcementError,
              "Portal administrator required for dependency approval"
      end

      unless item.status == "Active"
        raise EnforcementError,
              "Dependency approval requires an active CI"
      end

      if service.status == "Retired"
        raise EnforcementError,
              "Retired business service"
      end

      true
    end

    def verify_service_activation!(service:)
      unless @roles.include?("portal_admin")
        raise EnforcementError,
              "Portal administrator required for service activation"
      end

      gaps = BusinessServiceGovernance.activation_gaps(service)

      unless gaps.empty?
        raise EnforcementError,
              "Activation blocked: #{gaps.join(', ')}"
      end

      true
    end
  end
end
