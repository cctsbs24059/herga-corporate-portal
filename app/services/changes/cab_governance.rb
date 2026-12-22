module Changes
  class CabGovernance
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
    end

    def configure!(user_id:, membership_role:, active:, rationale:)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: :change_approve
      )

      unless @roles.include?(:portal_admin)
        raise AccessDenied, "Portal administrator required"
      end

      unless [ true, false ].include?(active)
        raise WorkflowConflict, "Invalid membership status"
      end

      reason = rationale.to_s.strip

      unless reason.length.between?(10, 2000)
        raise WorkflowConflict, "Governance rationale required"
      end

      if user_id.to_i == @actor.id
        raise WorkflowConflict, "Self-configuration prohibited"
      end

      ChangeCabMembership.transaction do
        user = User.lock.find(user_id)

        membership = ChangeCabMembership.find_or_initialize_by(
          user: user
        )

        membership.update!(
          configured_by: @actor,
          membership_role: membership_role,
          active: active,
          rationale: reason
        )

        membership
      end
    end
  end
end
