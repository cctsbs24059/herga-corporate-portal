module Itsm
  class AssignmentGovernance
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def configure_group!(group_id:, active:, rationale:)
      authorize!
      rationale = Audit.rationale!(rationale)
      validate_boolean!(active)

      ItsmAssignmentGroup.transaction do
        group = ItsmAssignmentGroup.lock.find(group_id)

        if !active && ItsmTicket.where(
          itsm_assignment_group_id: group.id
        ).where.not(status: %w[Closed Cancelled]).exists?
          raise WorkflowConflict,
                "Group has outstanding ticket responsibilities"
        end

        previous = group.attributes.slice("active")
        group.update!(active: active)

        audit!(
          group,
          "GroupStatusChanged",
          rationale,
          previous,
          group.attributes.slice("active")
        )

        group
      end
    end

    def configure_membership!(group_id:, user_id:,
                              membership_role:, active:,
                              rationale:)
      authorize!
      rationale = Audit.rationale!(rationale)
      validate_boolean!(active)

      unless ItsmGroupMembership::ROLES.include?(membership_role)
        raise WorkflowConflict, "Invalid membership role"
      end

      ItsmGroupMembership.transaction do
        group = ItsmAssignmentGroup.lock.find(group_id)
        user = User.find(user_id)

        membership = ItsmGroupMembership.find_or_initialize_by(
          itsm_assignment_group: group,
          user: user
        )

        if !active && ItsmTicket.where(
          itsm_assignment_group_id: group.id,
          assigned_to_id: user.id
        ).where.not(status: %w[Closed Cancelled]).exists?
          raise WorkflowConflict,
                "User has outstanding assigned tickets"
        end

        previous = membership.persisted? ?
          membership.attributes.slice("membership_role", "active") : {}

        membership.update!(
          membership_role: membership_role,
          active: active
        )

        audit!(
          membership,
          "MembershipConfigured",
          rationale,
          previous,
          membership.attributes.slice("membership_role", "active")
        )

        membership
      end
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        manage: true
      )
    end

    def validate_boolean!(value)
      unless value == true || value == false
        raise WorkflowConflict, "Boolean value required"
      end
    end

    def audit!(subject, action, rationale, previous, current)
      return if previous == current

      AdministrationAudit.record!(
        actor: @actor,
        subject: subject,
        action: action,
        rationale: rationale,
        previous_values: previous,
        new_values: current
      )
    end
  end
end
