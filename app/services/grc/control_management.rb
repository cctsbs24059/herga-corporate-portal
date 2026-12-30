# frozen_string_literal: true

module Grc
  class ControlManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:grc_read)
    end

    def register!(owner_id:, name:, description:, objective:,
                  control_nature:, execution_method:, frequency:,
                  key_control:, execution_procedure:,
                  evidence_requirements:)
      authorize!(:grc_manage)

      transaction do
        unless [ true, false, "0", "1" ].include?(key_control)
          raise WorkflowConflict, "Invalid key control indicator"
        end

        control = GrcControl.create!(
          owner: User.find(owner_id),
          registered_by: @actor,
          name: name,
          description: description,
          objective: objective,
          control_nature: control_nature,
          execution_method: execution_method,
          frequency: frequency,
          key_control: key_control == true || key_control == "1",
          execution_procedure: execution_procedure,
          evidence_requirements: evidence_requirements
        )

        audit!(
          control, "Registered", description,
          {}, control.attributes
        )

        control
      end
    end

    def assess!(id:, design_adequacy:, implementation_status:,
                rationale:, evidence:, limitations:)
      authorize!(:grc_manage)

      transaction do
        control = available_control!(id)

        assessment = control.grc_control_assessments.create!(
          assessed_by: @actor,
          design_adequacy: design_adequacy,
          implementation_status: implementation_status,
          rationale: text!(rationale),
          evidence: text!(evidence),
          limitations: text!(limitations),
          assessed_at: Time.current,
          control_snapshot: control.attributes
        )

        audit!(
          control, "Assessed", rationale,
          {}, assessment.attributes
        )

        assessment_ready =
          assessment.design_adequacy == "Adequate" &&
          assessment.implementation_status == "Implemented"

        if control.status == "Active" && !assessment_ready
          before = control.attributes

          control.update!(
            status: "Suspended",
            next_review_at: Time.current
          )

          audit!(
            control, "AutomaticallySuspended",
            "Latest assessment does not support active status",
            before, control.attributes
          )

          invalidate_linked_risks!(
            control, "Control design or implementation deteriorated"
          )
        end

        assessment
      end
    end

    def transition!(id:, status:, rationale:)
      authorize!(:grc_approve)

      transaction do
        control = available_control!(id)
        reason = text!(rationale)

        allowed = {
          "Draft" => %w[Active Retired],
          "Active" => %w[Suspended Retired],
          "Suspended" => %w[Active Retired]
        }

        unless allowed.fetch(control.status, []).include?(status)
          raise WorkflowConflict, "Invalid control transition"
        end

        if [ control.owner_id, control.registered_by_id ].include?(@actor.id)
          raise AccessDenied, "Independent governance decision required"
        end

        before = control.attributes
        attributes = { status: status }

        if status == "Active"
          if GrcFinding.open.where(grc_control_id: control.id).exists?
            raise WorkflowConflict,
              "Open assurance findings prevent control activation"
          end

          assessment = control.latest_assessment

          unless control.design_ready?
            raise WorkflowConflict,
              "Adequate design and verified implementation required"
          end

          if assessment.assessed_by_id == @actor.id
            raise AccessDenied, "Assessor cannot approve activation"
          end

          if assessment.assessed_at < 90.days.ago
            raise WorkflowConflict, "Current assessment required"
          end

          attributes.merge!(
            approved_by: @actor,
            approved_at: Time.current,
            next_review_at: 90.days.from_now
          )
        elsif status == "Retired"
          attributes.merge!(
            retired_at: Time.current,
            next_review_at: nil
          )
        else
          attributes[:next_review_at] = Time.current
        end

        control.update!(attributes)

        audit!(
          control, "StatusChanged", reason,
          before, control.attributes
        )

        if %w[Suspended Retired].include?(status)
          invalidate_linked_risks!(control, reason)
        end

        control
      end
    end

    def map!(id:, risk_id:, coverage:, rationale:)
      authorize!(:grc_manage)

      transaction do
        control = available_control!(id)
        risk = GrcRisk.lock.find(risk_id)

        if risk.status == "Closed"
          raise WorkflowConflict, "Closed risk cannot be mapped"
        end

        mapping = control.grc_risk_controls.create!(
          grc_risk: risk,
          mapped_by: @actor,
          coverage: coverage,
          rationale: text!(rationale)
        )

        audit!(
          control, "RiskMappingProposed", rationale,
          {}, mapping.attributes
        )

        mapping
      end
    end

    def approve_mapping!(id:, mapping_id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        control = available_control!(id)

        mapping = control.grc_risk_controls.lock.find(mapping_id)
        risk = GrcRisk.lock.find(mapping.grc_risk_id)

        unless control.status == "Active" &&
               control.design_ready? &&
               control.next_review_at &&
               control.next_review_at >= Time.current
          raise WorkflowConflict, "Current active control required"
        end

        unless mapping.status == "Proposed" && risk.status != "Closed"
          raise WorkflowConflict, "Mapping cannot be approved"
        end

        if [ mapping.mapped_by_id, risk.owner_id,
            control.owner_id ].include?(@actor.id)
          raise AccessDenied, "Independent mapping approval required"
        end

        before = mapping.attributes

        mapping.update!(
          status: "Approved",
          approved_by: @actor,
          approved_at: Time.current
        )

        audit!(
          control, "RiskMappingApproved", text!(rationale),
          before, mapping.attributes
        )

        invalidate_risk!(
          risk, control, "Approved control coverage changed"
        )

        mapping
      end
    end

    def withdraw_mapping!(id:, mapping_id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        control = GrcControl.lock.find(id)
        mapping = control.grc_risk_controls.lock.find(mapping_id)

        if mapping.status == "Withdrawn"
          raise WorkflowConflict, "Mapping already withdrawn"
        end

        risk = GrcRisk.lock.find(mapping.grc_risk_id)

        if [ mapping.mapped_by_id, risk.owner_id,
            control.owner_id ].include?(@actor.id)
          raise AccessDenied, "Independent withdrawal required"
        end

        before = mapping.attributes
        mapping.update!(status: "Withdrawn")

        audit!(
          control, "RiskMappingWithdrawn", text!(rationale),
          before, mapping.attributes
        )

        if before.fetch("status") == "Approved"
          invalidate_risk!(risk, control, rationale)
        end

        mapping
      end
    end

    private

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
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

    def available_control!(id)
      control = GrcControl.lock.find(id)

      if control.status == "Retired"
        raise WorkflowConflict, "Retired control cannot be modified"
      end

      control
    end

    def text!(value)
      text = value.to_s.strip

      unless text.length.between?(10, 20_000)
        raise WorkflowConflict, "Evidence must contain 10 to 20,000 characters"
      end

      text
    end

    def audit!(control, action, rationale, previous, current)
      control.grc_control_events.create!(
        actor: @actor,
        action: action,
        rationale: rationale,
        previous_values: previous,
        new_values: current,
        occurred_at: Time.current
      )
    end

    def invalidate_linked_risks!(control, rationale)
      ids = control.grc_risk_controls.approved.pluck(:grc_risk_id)

      GrcRisk.where(id: ids).order(:id).lock.each do |risk|
        invalidate_risk!(risk, control, rationale)
      end
    end

    def invalidate_risk!(risk, control, rationale)
      return if risk.status == "Closed"

      before = risk.attributes

      risk.update!(
        status: "Identified",
        next_review_at: Time.current
      )

      risk.grc_risk_events.create!(
        actor: @actor,
        action: "ControlCoverageChanged",
        rationale: rationale,
        previous_values: before,
        new_values: risk.attributes.merge(
          "control_id" => control.id,
          "control_status" => control.status
        ),
        occurred_at: Time.current
      )
    end
  end
end
