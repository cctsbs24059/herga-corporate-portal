module Grc
  class AssuranceManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:grc_read)
    end

    def plan!(control_id:, tester_id:, name:, frequency:,
              objective:, procedure:, sampling_method:,
              success_criteria:, next_test_at:)
      authorize!(:grc_manage)

      transaction do
        control = GrcControl.lock.find(control_id)
        require_available!(control)

        plan = GrcControlTestPlan.create!(
          grc_control: control,
          tester: User.find(tester_id),
          created_by: @actor,
          name: name,
          frequency: frequency,
          objective: objective,
          procedure: procedure,
          sampling_method: sampling_method,
          success_criteria: success_criteria,
          next_test_at: future_time!(next_test_at)
        )

        audit!(control, "TestPlanCreated", objective, {}, plan.attributes)
        plan
      end
    end

    def approve_plan!(id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        plan = GrcControlTestPlan.lock.find(id)
        control = GrcControl.lock.find(plan.grc_control_id)

        require_available!(control)

        conflict!("Only draft plans may be approved") unless plan.status == "Draft"

        independent!(
          plan.created_by_id, plan.tester_id, control.owner_id
        )

        before = plan.attributes

        plan.update!(
          status: "Approved",
          approved_by: @actor,
          approved_at: Time.current
        )

        audit!(control, "TestPlanApproved", text!(rationale),
          before, plan.attributes)

        plan
      end
    end

    def retire_plan!(id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        plan = GrcControlTestPlan.lock.find(id)
        control = GrcControl.lock.find(plan.grc_control_id)

        independent!(plan.created_by_id, plan.tester_id, control.owner_id)

        conflict!("Plan already retired") if plan.status == "Retired"

        before = plan.attributes
        plan.update!(status: "Retired")

        audit!(control, "TestPlanRetired", text!(rationale),
          before, plan.attributes)

        plan
      end
    end

    def execute!(plan_id:, period_start:, period_end:,
                 population_size:, sample_size:, exception_count:,
                 result:, evidence:, conclusion:, limitations:)
      authorize!(:grc_manage)

      transaction do
        plan = GrcControlTestPlan.lock.find(plan_id)
        control = GrcControl.lock.find(plan.grc_control_id)

        require_available!(control)

        conflict!("Approved test plan required") unless plan.status == "Approved"

        unless plan.tester_id == @actor.id
          raise AccessDenied, "Only the assigned tester may execute this plan"
        end

        test = plan.grc_control_tests.create!(
          performed_by: @actor,
          period_start: period_start,
          period_end: period_end,
          population_size: integer!(population_size),
          sample_size: integer!(sample_size),
          exception_count: integer!(exception_count),
          result: result,
          evidence: text!(evidence),
          conclusion: text!(conclusion),
          limitations: text!(limitations),
          performed_at: Time.current,
          plan_snapshot: plan.attributes
        )

        audit!(control, "ControlTestExecuted", conclusion, {}, test.attributes)

        test
      end
    end

    def review!(id:, decision:, rationale:, severity: nil,
                finding_title: nil, finding_description: nil,
                finding_due_at: nil)
      authorize!(:grc_approve)

      transaction do
        test = GrcControlTest.lock.find(id)
        plan = GrcControlTestPlan.lock.find(test.grc_control_test_plan_id)
        control = GrcControl.lock.find(plan.grc_control_id)

        independent!(test.performed_by_id, control.owner_id)

        if test.grc_assurance_review
          conflict!("Test already independently reviewed")
        end

        review = GrcAssuranceReview.create!(
          grc_control_test: test,
          reviewed_by: @actor,
          decision: decision,
          rationale: text!(rationale),
          reviewed_at: Time.current
        )

        audit!(control, "AssuranceReviewed", rationale, {}, review.attributes)

        if decision == "Approved"
          if test.adverse?
            finding = GrcFinding.create!(
              grc_control: control,
              grc_control_test: test,
              owner: control.owner,
              raised_by: @actor,
              title: finding_title,
              severity: severity,
              description: text!(finding_description),
              due_at: future_time!(finding_due_at)
            )

            audit!(control, "FindingRaised", finding.description,
              {}, finding.attributes, finding: finding)

            invalidate_coverage!(control, finding)
          end

          if test.result == "Effective" && plan.status == "Approved"
            interval = {
              "Monthly" => 1.month,
              "Quarterly" => 3.months,
              "SemiAnnual" => 6.months,
              "Annually" => 1.year
            }[plan.frequency]

            if interval
              before = plan.attributes
              plan.update!(next_test_at: Time.current + interval)

              audit!(control, "TestScheduleAdvanced",
                "Approved effective control test",
                before, plan.attributes)
            end
          end
        end

        review
      end
    end

    def analyse_finding!(id:, root_cause:)
      authorize!(:grc_manage)

      transaction do
        finding = GrcFinding.lock.find(id)
        require_open!(finding)
        require_finding_owner!(finding)

        before = finding.attributes
        finding.update!(root_cause: text!(root_cause))

        audit!(finding.grc_control, "RootCauseRecorded", root_cause,
          before, finding.attributes, finding: finding)

        finding
      end
    end

    def remediation!(id:, assigned_to_id:, description:,
                     success_criteria:, due_at:)
      authorize!(:grc_manage)

      transaction do
        finding = GrcFinding.lock.find(id)
        require_open!(finding)
        require_finding_owner!(finding)

        conflict!("Root cause analysis required") if finding.root_cause.blank?

        deadline = future_time!(due_at)

        conflict!("Action deadline exceeds finding deadline") if deadline > finding.due_at

        action = finding.grc_remediation_actions.create!(
          assigned_to: User.find(assigned_to_id),
          created_by: @actor,
          description: text!(description),
          success_criteria: text!(success_criteria),
          due_at: deadline
        )

        before = finding.attributes
        finding.update!(status: "Remediation")

        audit!(finding.grc_control, "RemediationCreated", description,
          before, finding.attributes.merge("action" => action.attributes),
          finding: finding)

        action
      end
    end

    def complete_action!(id:, evidence:)
      authorize!(:grc_manage)

      transaction do
        action = GrcRemediationAction.lock.find(id)
        finding = GrcFinding.lock.find(action.grc_finding_id)

        require_open!(finding)

        unless action.assigned_to_id == @actor.id
          raise AccessDenied, "Only the assigned action owner may complete remediation"
        end

        conflict!("Action already completed") unless action.status == "Open"

        before = action.attributes

        action.update!(
          status: "Completed",
          completion_evidence: text!(evidence),
          completed_at: Time.current
        )

        audit!(finding.grc_control, "RemediationCompleted", evidence,
          before, action.attributes, finding: finding)

        if finding.grc_remediation_actions.outstanding.none?
          previous = finding.attributes
          finding.update!(status: "PendingRetest")

          audit!(finding.grc_control, "RetestRequired",
            "All remediation actions completed",
            previous, finding.attributes, finding: finding)
        end

        action
      end
    end

    def close_finding!(id:, retest_id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        finding = GrcFinding.lock.find(id)
        control = GrcControl.lock.find(finding.grc_control_id)

        require_open!(finding)

        actions = finding.grc_remediation_actions

        independent!(
          finding.owner_id,
          control.owner_id,
          *actions.pluck(:assigned_to_id)
        )

        unless finding.status == "PendingRetest" &&
               actions.exists? &&
               actions.outstanding.none?
          conflict!("All remediation must be completed")
        end

        retest = GrcControlTest.lock.find(retest_id)
        review = retest.grc_assurance_review

        independent!(retest.performed_by_id)

        latest_completion = actions.maximum(:completed_at)

        unless retest.grc_control.id == control.id &&
               retest.id != finding.grc_control_test_id &&
               retest.result == "Effective" &&
               review&.decision == "Approved" &&
               retest.performed_at > latest_completion &&
               retest.period_start > latest_completion.to_date
          conflict!("Approved effective post-remediation retest required")
        end

        later_adverse = GrcControlTest
          .joins(:grc_control_test_plan, :grc_assurance_review)
          .where(grc_control_test_plans: { grc_control_id: control.id })
          .where(grc_assurance_reviews: { decision: "Approved" })
          .where(result: %w[PartiallyEffective Ineffective])
          .where("grc_control_tests.performed_at > ?", retest.performed_at)
          .exists?

        conflict!("Later adverse assurance prevents closure") if later_adverse

        before = finding.attributes

        finding.update!(
          status: "Closed",
          retest: retest,
          closed_by: @actor,
          closed_at: Time.current,
          closure_rationale: text!(rationale)
        )

        audit!(control, "FindingClosed", rationale,
          before, finding.attributes, finding: finding)

        finding
      end
    end

    private

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: permission
      )
    end

    def transaction(&block)
      ActiveRecord::Base.transaction do
        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{RiskManagement::LOCK_KEY})"
        )

        block.call
      end
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def independent!(*ids)
      if ids.compact.include?(@actor.id)
        raise AccessDenied, "Independent governance decision required"
      end
    end

    def require_available!(control)
      conflict!("Retired control is unavailable") if control.status == "Retired"
    end

    def require_open!(finding)
      conflict!("Closed finding cannot be modified") if finding.status == "Closed"
    end

    def require_finding_owner!(finding)
      unless finding.owner_id == @actor.id
        raise AccessDenied, "Finding owner must perform this operation"
      end
    end

    def text!(value)
      value = value.to_s.strip

      unless value.length.between?(10, 20_000)
        conflict!("Evidence must contain 10 to 20,000 characters")
      end

      value
    end

    def integer!(value)
      Integer(value.to_s, 10)
    rescue ArgumentError, TypeError
      conflict!("Invalid integer")
    end

    def future_time!(value)
      result = value.respond_to?(:to_time) && !value.is_a?(String) ?
        value.to_time : Time.zone.parse(value.to_s)

      conflict!("Future deadline required") unless result && result > Time.current

      result
    rescue ArgumentError, TypeError
      conflict!("Invalid deadline")
    end

    def audit!(control, action, rationale, previous, current, finding: nil)
      GrcAssuranceEvent.create!(
        grc_control: control,
        grc_finding: finding,
        actor: @actor,
        action: action,
        rationale: rationale,
        previous_values: previous,
        new_values: current,
        occurred_at: Time.current
      )
    end

    def invalidate_coverage!(control, finding)
      if control.status == "Active"
        before = control.attributes

        control.update!(
          status: "Suspended",
          next_review_at: Time.current
        )

        control.grc_control_events.create!(
          actor: @actor,
          action: "AssuranceSuspension",
          rationale: "Approved adverse assurance: #{finding.finding_number}",
          previous_values: before,
          new_values: control.attributes,
          occurred_at: Time.current
        )
      end

      ids = control.grc_risk_controls.approved.pluck(:grc_risk_id)

      GrcRisk.where(id: ids).order(:id).lock.each do |risk|
        next if risk.status == "Closed"

        before = risk.attributes

        risk.update!(
          status: "Identified",
          next_review_at: Time.current
        )

        risk.grc_risk_events.create!(
          actor: @actor,
          action: "AdverseControlAssurance",
          rationale: "Risk reassessment required: #{finding.finding_number}",
          previous_values: before,
          new_values: risk.attributes,
          occurred_at: Time.current
        )
      end
    end
  end
end
