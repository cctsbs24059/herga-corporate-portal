# frozen_string_literal: true

module Grc
  class Administration
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:grc_read)
    end

    def category!(code:, name:, description:)
      authorize!(:grc_administer)

      GrcRiskCategory.create!(
        code: code.to_s.strip.upcase,
        name: name,
        description: evidence!(description),
        active: true
      )
    end

    def draft_appetite!(category_id:, appetite_score:, tolerance_score:, rationale:)
      authorize!(:grc_administer)

      GrcRiskAppetite.create!(
        grc_risk_category: GrcRiskCategory.active.find(category_id),
        appetite_score: score!(appetite_score),
        tolerance_score: score!(tolerance_score),
        rationale: evidence!(rationale)
      )
    end

    def approve_appetite!(id:, rationale:)
      authorize!(:grc_approve)

      transaction do
        appetite = GrcRiskAppetite.lock.find(id)

        unless appetite.status == "Draft"
          raise WorkflowConflict, "Only draft appetite can be approved"
        end

        GrcRiskAppetite.where(
          grc_risk_category_id: appetite.grc_risk_category_id,
          status: "Approved"
        ).update_all(status: "Retired", updated_at: Time.current)

        appetite.update!(
          status: "Approved",
          approved_by: @actor,
          approved_at: Time.current,
          rationale: "#{appetite.rationale}\nApproval: #{evidence!(rationale)}"
        )

        # A changed appetite requires review of existing acceptances.
        GrcRisk.where(
          grc_risk_category_id: appetite.grc_risk_category_id,
          status: %w[Accepted PendingAcceptance]
        ).lock.each do |risk|
          before = risk.attributes

          risk.update!(
            status: "Assessed",
            next_review_at: Time.current
          )

          risk.grc_risk_events.create!(
            actor: @actor,
            action: "AppetiteChanged",
            rationale: rationale,
            previous_values: before,
            new_values: risk.attributes,
            occurred_at: Time.current
          )
        end

        appetite
      end
    end

    def authority!(user_id:, maximum_score:, valid_until:, rationale:)
      authorize!(:grc_administer)

      transaction do
        user = User.find(user_id)

        if user.id == @actor.id
          raise AccessDenied, "Self-delegation prohibited"
        end

        expiry = Time.zone.parse(valid_until.to_s)

        unless expiry && expiry > Time.current && expiry <= 365.days.from_now
          raise WorkflowConflict, "Authority must expire within one year"
        end

        if GrcRiskAuthority.where(user: user, active: true).exists?
          raise WorkflowConflict, "Revoke the existing authority first"
        end

        GrcRiskAuthority.create!(
          user: user,
          configured_by: @actor,
          maximum_score: score!(maximum_score),
          valid_until: expiry,
          rationale: evidence!(rationale),
          active: true
        )
      end
    rescue ArgumentError
      raise WorkflowConflict, "Invalid authority expiry"
    end

    def revoke_authority!(id:, rationale:)
      authorize!(:grc_administer)

      transaction do
        authority = GrcRiskAuthority.lock.find(id)

        unless authority.active?
          raise WorkflowConflict, "Authority is already inactive"
        end

        authority.update!(
          active: false,
          rationale: "#{authority.rationale}\nRevoked: #{evidence!(rationale)}"
        )

        authority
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

    def score!(value)
      unless value.to_s.match?(/\A(?:[1-9]|1[0-9]|2[0-5])\z/)
        raise WorkflowConflict, "Score must be an integer from 1 to 25"
      end

      value.to_i
    end

    def evidence!(value)
      text = value.to_s.strip

      unless text.length.between?(10, 20_000)
        raise WorkflowConflict, "Rationale must contain 10 to 20,000 characters"
      end

      text
    end
  end
end
