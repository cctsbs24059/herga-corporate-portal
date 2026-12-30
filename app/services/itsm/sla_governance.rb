module Itsm
  class SlaGovernance
    LOCK_ID = 7_202_612_040_501

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def register!(code:, name:, ticket_type:, priority:,
                  response_minutes:, resolution_minutes:,
                  rationale:)
      authorize!
      rationale = Audit.rationale!(rationale)

      ItsmSlaPolicy.transaction do
        policy = ItsmSlaPolicy.create!(
          code: code,
          name: name,
          ticket_type: ticket_type,
          priority: priority,
          response_minutes: response_minutes,
          resolution_minutes: resolution_minutes,
          active: false
        )

        AdministrationAudit.record!(
          actor: @actor,
          subject: policy,
          action: "SlaPolicyRegistered",
          rationale: rationale,
          new_values: policy.attributes
        )

        policy
      end
    end

    def configure_status!(policy_id:, active:, rationale:)
      authorize!
      rationale = Audit.rationale!(rationale)

      unless active == true || active == false
        raise WorkflowConflict, "Boolean value required"
      end

      ItsmSlaPolicy.transaction do
        ItsmSlaPolicy.connection.execute(
          "SELECT pg_advisory_xact_lock(#{LOCK_ID})"
        )

        policy = ItsmSlaPolicy.lock.find(policy_id)

        if active && ItsmSlaPolicy.active.where(
          ticket_type: policy.ticket_type,
          priority: policy.priority
        ).where.not(id: policy.id).exists?
          raise WorkflowConflict,
                "An active SLA already exists for this classification"
        end

        previous = policy.attributes.slice("active")
        policy.update!(active: active)

        if previous != policy.attributes.slice("active")
          AdministrationAudit.record!(
            actor: @actor,
            subject: policy,
            action: "SlaPolicyStatusChanged",
            rationale: rationale,
            previous_values: previous,
            new_values: policy.attributes.slice("active")
          )
        end

        policy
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
  end
end
