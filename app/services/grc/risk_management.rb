# frozen_string_literal: true

module Grc
  class RiskManagement
    LOCK_KEY = 9_202_612_040

    LINKS = {
      "ci" => [ CmdbConfigurationItem, GrcRiskConfigurationItem, :cmdb_configuration_item ],
      "service" => [ CmdbBusinessService, GrcRiskBusinessService, :cmdb_business_service ],
      "ticket" => [ ItsmTicket, GrcRiskTicket, :itsm_ticket ],
      "change" => [ ChangeRequest, GrcRiskChange, :change_request ]
    }.freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:grc_read)
    end

    def register!(category_id:, owner_id:, title:, description:, cause:, consequence:)
      authorize!(:grc_manage)

      transaction do
        category = GrcRiskCategory.active.find(category_id)

        risk = GrcRisk.create!(
          grc_risk_category: category,
          owner: User.find(owner_id),
          registered_by: @actor,
          title: title,
          description: description,
          cause: cause,
          consequence: consequence,
          next_review_at: 90.days.from_now
        )

        audit!(risk, "Registered", description, {}, risk.attributes)
        risk
      end
    end

    def assess!(id:, inherent_likelihood:, inherent_impact:,
                residual_likelihood:, residual_impact:,
                rationale:, existing_controls:, evidence:)
      authorize!(:grc_manage)

      transaction do
        risk = open_risk!(id)
        before = risk.attributes

        dimensions = [
          inherent_likelihood, inherent_impact,
          residual_likelihood, residual_impact
        ].map { |value| dimension!(value) }

        assessment = risk.grc_risk_assessments.create!(
          assessed_by: @actor,
          inherent_likelihood: dimensions[0],
          inherent_impact: dimensions[1],
          residual_likelihood: dimensions[2],
          residual_impact: dimensions[3],
          rationale: evidence_text!(rationale),
          existing_controls: evidence_text!(existing_controls),
          evidence: evidence_text!(evidence),
          assessed_at: Time.current
        )

        risk.update!(
          status: risk.grc_risk_treatments.outstanding.exists? ?
            "Treatment" : "Assessed",
          next_review_at: 90.days.from_now
        )

        audit!(
          risk, "Assessed", rationale, before,
          risk.attributes.merge("assessment" => assessment.attributes)
        )

        assessment
      end
    end

    def treatment!(id:, assigned_to_id:, strategy:, description:,
                   success_criteria:, due_at:)
      authorize!(:grc_manage)

      transaction do
        risk = open_risk!(id)
        require_assessment!(risk)

        due = future_time!(due_at)

        before = risk.attributes

        treatment = risk.grc_risk_treatments.create!(
          assigned_to: User.find(assigned_to_id),
          strategy: strategy,
          description: evidence_text!(description),
          success_criteria: evidence_text!(success_criteria),
          due_at: due
        )

        risk.update!(status: "Treatment")

        audit!(
          risk, "TreatmentRegistered", description, before,
          risk.attributes.merge("treatment" => treatment.attributes)
        )

        treatment
      end
    end

    def treatment_progress!(id:, treatment_id:, status:, rationale:)
      authorize!(:grc_manage)

      transaction do
        risk = open_risk!(id)
        treatment = risk.grc_risk_treatments.lock.find(treatment_id)

        allowed = {
          "Planned" => %w[InProgress Cancelled],
          "InProgress" => %w[Completed Cancelled]
        }

        unless allowed.fetch(treatment.status, []).include?(status)
          raise WorkflowConflict, "Invalid treatment transition"
        end

        evidence = evidence_text!(rationale)
        before = treatment.attributes

        attributes = { status: status }

        if status == "Completed"
          attributes.merge!(
            completed_at: Time.current,
            completion_evidence: evidence
          )
        end

        treatment.update!(attributes)

        risk.update!(status: "Treatment")

        audit!(
          risk, "TreatmentProgress", evidence,
          before, treatment.attributes
        )

        treatment
      end
    end

    def request_acceptance!(id:, rationale:)
      authorize!(:grc_manage)

      transaction do
        risk = open_risk!(id)

        unless %w[Assessed Treatment].include?(risk.status)
          raise WorkflowConflict, "Risk is not ready for acceptance"
        end

        assessment = require_assessment!(risk)
        require_current_assessment!(risk, assessment)

        if risk.grc_risk_treatments.outstanding.exists?
          raise WorkflowConflict, "Outstanding treatments remain"
        end

        require_appetite!(risk, assessment)

        before = risk.attributes

        risk.update!(status: "PendingAcceptance")

        audit!(
          risk, "AcceptanceRequested", evidence_text!(rationale),
          before, risk.attributes
        )

        risk
      end
    end

    def decide!(id:, decision:, rationale:, expires_at: nil)
      authorize!(:grc_approve)

      transaction do
        risk = open_risk!(id)

        unless risk.status == "PendingAcceptance"
          raise WorkflowConflict, "Acceptance has not been requested"
        end

        assessment = require_assessment!(risk)
        require_current_assessment!(risk, assessment)

        unless %w[Accepted Rejected].include?(decision)
          raise WorkflowConflict, "Invalid decision"
        end

        authority = GrcRiskAuthority.lock.find_by(
          user_id: @actor.id,
          active: true
        )

        unless authority&.permits?(assessment.residual_score)
          raise AccessDenied, "Delegated acceptance authority is insufficient"
        end

        expiry = nil

        if decision == "Accepted"
          require_appetite!(risk, assessment)

          if risk.grc_risk_treatments.outstanding.exists?
            raise WorkflowConflict, "Outstanding treatments remain"
          end

          expiry = future_time!(expires_at)

          if expiry > 365.days.from_now
            raise WorkflowConflict, "Acceptance cannot exceed 365 days"
          end
        end

        before = risk.attributes

        acceptance = risk.grc_risk_acceptances.create!(
          grc_risk_assessment: assessment,
          grc_risk_authority: authority,
          decided_by: @actor,
          decision: decision,
          rationale: evidence_text!(rationale),
          decided_at: Time.current,
          expires_at: expiry,
          authority_snapshot: authority.attributes
        )

        risk.update!(
          status: decision == "Accepted" ? "Accepted" : "Treatment",
          next_review_at: expiry || 30.days.from_now
        )

        audit!(
          risk, "Acceptance#{decision}", rationale, before,
          risk.attributes.merge("acceptance" => acceptance.attributes)
        )

        acceptance
      end
    end

    def close!(id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        risk = open_risk!(id)
        assessment = require_assessment!(risk)
        require_current_assessment!(risk, assessment)

        if [ risk.owner_id, risk.registered_by_id,
            assessment.assessed_by_id ].include?(@actor.id)
          raise AccessDenied, "Independent closure is required"
        end

        if risk.grc_risk_treatments.outstanding.exists?
          raise WorkflowConflict, "Outstanding treatments remain"
        end

        appetite = require_appetite!(risk, assessment)

        unless appetite.exposure(assessment.residual_score) == "WithinAppetite"
          raise WorkflowConflict, "Residual exposure exceeds appetite"
        end

        unless %w[Assessed Treatment Accepted].include?(risk.status)
          raise WorkflowConflict, "Risk cannot be closed in this state"
        end

        before = risk.attributes

        risk.update!(
          status: "Closed",
          closed_at: Time.current,
          next_review_at: nil
        )

        audit!(
          risk, "Closed", evidence_text!(rationale),
          before, risk.attributes
        )

        risk
      end
    end

    def link!(id:, kind:, target_id:, rationale:)
      authorize!(:grc_manage)

      transaction do
        risk = open_risk!(id)

        unless LINKS.key?(kind)
          raise WorkflowConflict, "Unsupported enterprise association"
        end

        target_class, link_class, association = LINKS.fetch(kind)
        target = target_class.find(target_id)

        if target.respond_to?(:status) && target.status == "Retired"
          raise WorkflowConflict, "Retired objects cannot be linked"
        end

        link = link_class.create!(
          grc_risk: risk,
          association => target,
          rationale: evidence_text!(rationale)
        )

        before = risk.attributes

        if risk.latest_assessment
          risk.update!(
            status: "Identified",
            next_review_at: Time.current
          )
        end

        audit!(
          risk, "EnterpriseLinked", rationale, before,
          risk.attributes.merge("link" => link.attributes, "kind" => kind)
        )

        link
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
          "SELECT pg_advisory_xact_lock(#{LOCK_KEY})"
        )
        block.call
      end
    end

    def open_risk!(id)
      risk = GrcRisk.lock.find(id)

      if risk.status == "Closed"
        raise WorkflowConflict, "Closed risk cannot be modified"
      end

      risk
    end

    def require_assessment!(risk)
      risk.latest_assessment ||
        raise(WorkflowConflict, "Risk assessment required")
    end

    def require_current_assessment!(risk, assessment)
      raise Grc::WorkflowConflict, "Current risk assessment required" unless risk.assessment_current?
      stale = risk.status == "Identified" ||
        risk.grc_risk_treatments.where(
          "updated_at > ?", assessment.assessed_at
        ).exists? ||
        risk.grc_risk_events.where(action: "EnterpriseLinked").where(
          "occurred_at > ?", assessment.assessed_at
        ).exists?

      if stale
        raise WorkflowConflict, "Risk reassessment required"
      end
    end

    def require_appetite!(risk, assessment)
      appetite = GrcRiskAppetite.find_by(
        grc_risk_category_id: risk.grc_risk_category_id,
        status: "Approved"
      )

      unless appetite
        raise WorkflowConflict, "Approved risk appetite is required"
      end

      if appetite.exposure(assessment.residual_score) == "AboveTolerance"
        raise WorkflowConflict, "Residual risk exceeds approved tolerance"
      end

      appetite
    end

    def dimension!(value)
      unless value.to_s.match?(/\A[1-5]\z/)
        raise WorkflowConflict, "Risk dimensions must be integers from 1 to 5"
      end

      value.to_i
    end

    def future_time!(value)
      time = value.respond_to?(:to_time) && !value.is_a?(String) ?
        value.to_time : Time.zone.parse(value.to_s)

      unless time && time > Time.current
        raise WorkflowConflict, "A future date and time is required"
      end

      time
    rescue ArgumentError
      raise WorkflowConflict, "Invalid date and time"
    end

    def evidence_text!(value)
      text = value.to_s.strip

      unless text.length.between?(10, 20_000)
        raise WorkflowConflict, "Evidence must contain 10 to 20,000 characters"
      end

      text
    end

    def audit!(risk, action, rationale, previous, current)
      risk.grc_risk_events.create!(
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
