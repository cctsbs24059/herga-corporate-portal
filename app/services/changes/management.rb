module Changes
  class Management
    TRANSITIONS = {
      "Scheduled" => [],
      "Implementing" => [],
      "Implemented" => [],
      "Failed" => [],
      "RolledBack" => [],

      "Draft" => %w[Submitted Cancelled],
      "Submitted" => %w[UnderReview Cancelled],
      "UnderReview" => %w[Authorised Rejected Cancelled],
      "Authorised" => [],
      "Rejected" => [],
      "Cancelled" => []
    }.transform_values(&:freeze).freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:change_read)
    end

    def register!(title:, description:, change_type:, business_service_id: nil)
      authorize!(:change_manage)

      ChangeRequest.transaction do
        service = if business_service_id.present?
          CmdbBusinessService.find(business_service_id)
        end

        if service&.status == "Retired"
          raise WorkflowConflict, "Retired business service"
        end

        change = ChangeRequest.create!(
          title: title,
          description: description,
          change_type: change_type,
          requested_by: @actor,
          cmdb_business_service: service
        )

        audit!(
          change, "Registered",
          "Change request registered",
          {}, { status: change.status }
        )

        change
      end
    end

    def plan!(id:, implementation_plan:, test_plan:,
              rollback_plan:, success_criteria:, rationale:)
      authorize!(:change_manage)
      reason = rationale!(rationale)

      with_change(id) do |change|
        require_draft!(change)

        plan = change.change_plan || change.build_change_plan
        previous = plan.attributes.slice(
          "implementation_plan", "test_plan",
          "rollback_plan", "success_criteria"
        )

        plan.update!(
          implementation_plan: implementation_plan,
          test_plan: test_plan,
          rollback_plan: rollback_plan,
          success_criteria: success_criteria
        )

        invalidate_risk!(change, reason)

        audit!(
          change, "PlanUpdated", reason,
          previous,
          plan.attributes.slice(*previous.keys)
        )

        change
      end
    end

    def link_ci!(id:, ci_id:, rationale:)
      authorize!(:change_manage)
      reason = rationale!(rationale)

      with_change(id) do |change|
        require_draft!(change)

        ci = CmdbConfigurationItem.find(ci_id)

        if ci.status == "Retired"
          raise WorkflowConflict, "Retired configuration item"
        end

        change.change_configuration_items.create!(
          cmdb_configuration_item: ci,
          description: reason
        )

        invalidate_risk!(change, reason)

        audit!(
          change, "ConfigurationItemLinked", reason,
          {}, { ci_id: ci.id }
        )

        change
      end
    end

    def link_ticket!(id:, ticket_id:, rationale:)
      authorize!(:change_manage)
      reason = rationale!(rationale)

      with_change(id) do |change|
        require_draft!(change)

        ticket = ItsmTicket.find(ticket_id)

        change.change_ticket_links.create!(
          itsm_ticket: ticket,
          description: reason
        )

        invalidate_risk!(change, reason)

        audit!(
          change, "TicketLinked", reason,
          {}, { ticket_id: ticket.id }
        )

        change
      end
    end


    def transition!(id:, status:, rationale:)
      if %w[Authorised Rejected].include?(status)
        return decide!(
          id: id,
          decision: status == "Authorised" ? "Approve" : "Reject",
          rationale: rationale
        )
      end

      authorize!(:change_manage)
      reason = rationale!(rationale)

      with_change(id) do |change|
        previous = change.status

        unless TRANSITIONS.fetch(previous).include?(status)
          raise WorkflowConflict, "Invalid change transition"
        end

        if status == "Submitted"
          validate_readiness!(change)
          validate_risk!(change)
        end

        attributes = { status: status }

        if status == "Submitted"
          attributes[:submitted_at] = Time.current
        end

        change.update!(attributes)

        audit!(
          change, "StatusChanged", reason,
          { status: previous },
          { status: status }
        )

        change
      end
    end

    def decide!(id:, decision:, rationale:)
      authorize!(:change_approve)
      reason = rationale!(rationale)

      unless %w[Approve Reject].include?(decision)
        raise WorkflowConflict, "Invalid approval decision"
      end

      with_change(id) do |change|
        unless change.status == "UnderReview"
          raise WorkflowConflict, "Change is not under review"
        end

        if change.requested_by_id == @actor.id
          raise WorkflowConflict, "Independent decision required"
        end

        membership = ChangeCabMembership.lock.active.find_by(
          user_id: @actor.id
        )

        unless membership
          raise AccessDenied, "Active CAB membership required"
        end

        assessment = validate_risk!(change)

        validate_readiness!(change) if decision == "Approve"

        if change.change_approval_decisions.exists?(
          decided_by_id: @actor.id
        )
          raise WorkflowConflict, "Decision already recorded"
        end

        change.change_approval_decisions.create!(
          change_risk_assessment: assessment,
          decided_by: @actor,
          decision: decision,
          rationale: reason,
          decided_at: Time.current
        )

        audit!(
          change, "CabDecisionRecorded", reason,
          {},
          {
            decision: decision,
            assessment_id: assessment.id,
            membership_id: membership.id
          }
        )

        active_members = ChangeCabMembership.active.select(:user_id)

        approvals = change.change_approval_decisions
          .where(decision: "Approve", decided_by_id: active_members)
          .count

        target = if decision == "Reject"
          "Rejected"
        elsif approvals >= assessment.required_approvals
          "Authorised"
        end

        if target
          attributes = { status: target }

          if target == "Authorised"
            attributes[:approved_by] = @actor
            attributes[:approved_at] = Time.current
          end

          change.update!(attributes)

          audit!(
            change, "StatusChanged", reason,
            { status: "UnderReview" },
            {
              status: target,
              approvals: approvals,
              required_approvals: assessment.required_approvals
            }
          )
        end

        change
      end
    end


    private


    def validate_risk!(change)
      assessment = change.change_risk_assessment

      unless assessment &&
             assessment.risk_level == change.risk_level
        raise WorkflowConflict, "Current risk assessment required"
      end

      assessment
    end

    def invalidate_risk!(change, reason)
      assessment = change.change_risk_assessment
      return unless assessment

      assessment.destroy!
      change.update!(risk_level: "Unassessed")

      audit!(
        change, "RiskAssessmentInvalidated", reason,
        { risk_level: assessment.risk_level },
        { risk_level: "Unassessed" }
      )
    end

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def with_change(id)
      ChangeRequest.transaction do
        change = ChangeRequest.lock.find(id)
        yield change
      end
    end

    def require_draft!(change)
      unless change.status == "Draft"
        raise WorkflowConflict, "Only draft changes can be modified"
      end
    end

    def validate_readiness!(change)
      unless change.change_plan&.valid?
        raise WorkflowConflict, "Complete change plan required"
      end

      unless change.change_configuration_items.exists?
        raise WorkflowConflict, "Affected configuration item required"
      end

      if change.cmdb_configuration_items.where(status: "Retired").exists?
        raise WorkflowConflict, "Change contains retired configuration items"
      end

      if change.cmdb_business_service&.status == "Retired"
        raise WorkflowConflict, "Business service is retired"
      end
    end

    def rationale!(value)
      reason = value.to_s.strip

      unless reason.length.between?(10, 2000)
        raise WorkflowConflict, "Rationale must contain 10-2000 characters"
      end

      reason
    end

    def audit!(change, action, rationale, previous, current)
      change.change_events.create!(
        actor: @actor,
        action: action,
        rationale: rationale,
        previous_values: previous,
        new_values: current,
        occurred_at: Time.current
      )
    end
  end
end
