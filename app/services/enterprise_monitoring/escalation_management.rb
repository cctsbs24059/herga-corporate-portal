module EnterpriseMonitoring
  class EscalationManagement
    class WorkflowConflict < StandardError; end

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register!(code:, name:, description:,
                  minimum_severity: "High",
                  minimum_alert_count: 1)

      authorize!(:manage)

      locked do
        policy = EnterpriseEscalationPolicy.create!(
          code: code,
          name: name,
          description: description,
          minimum_severity: minimum_severity,
          minimum_alert_count: minimum_alert_count,
          registered_by: @actor,
          active: false
        )

        event!(
          policy,
          "PolicyRegistered",
          description
        )

        policy
      end
    end

    def activate!(policy_id:, rationale:)
      authorize!(:approve)

      locked do
        policy = EnterpriseEscalationPolicy.lock.find(policy_id)

        conflict!("Policy already active") if policy.active?

        if policy.registered_by_id == @actor.id
          conflict!("Independent policy approval required")
        end

        policy.update!(
          active: true,
          approved_by: @actor,
          approved_at: Time.current
        )

        event!(policy, "PolicyActivated", rationale)

        policy
      end
    end

    def deactivate!(policy_id:, rationale:)
      authorize!(:approve)

      locked do
        policy = EnterpriseEscalationPolicy.lock.find(policy_id)

        conflict!("Policy is not active") unless policy.active?

        policy.update!(active: false)

        event!(policy, "PolicyDeactivated", rationale)

        policy
      end
    end

    def link_existing_ticket!(record_id:, ticket_id:, rationale:)
      authorize!(:manage)

      locked do
        record = EnterpriseEscalationRecord.lock.find(record_id)
        policy = record.enterprise_escalation_policy

        conflict!("Inactive escalation policy") unless policy.active?

        unless record.status == "PendingReview"
          conflict!("Escalation is not pending review")
        end

        alert = record.enterprise_monitoring_alert

        unless %w[Active Acknowledged].include?(alert.status)
          conflict!("Alert is no longer open")
        end

        target = alert.enterprise_alert_rule.enterprise_monitoring_target

        unless target.active? &&
            target.enterprise_monitoring_profile.active? &&
            alert.enterprise_alert_rule.active? &&
            Health.eligible_ci?(target.cmdb_configuration_item)
          conflict!("Alert is outside active monitoring scope")
        end

        maintenance = MaintenanceAwareness.new.call(
          configuration_item_id: record.cmdb_configuration_item_id
        )

        if maintenance[:maintenance_active]
          conflict!("Authorised maintenance is active")
        end

        ticket = ItsmTicket.find(ticket_id)

        unless ItsmTicketCi.exists?(
          itsm_ticket_id: ticket.id,
          cmdb_configuration_item_id: record.cmdb_configuration_item_id
        )
          conflict!("Ticket does not reference the affected CI")
        end

        record.update!(
          status: "Linked",
          itsm_ticket: ticket,
          linked_at: Time.current
        )

        event!(
          policy,
          "ExistingTicketLinked",
          rationale,
          record: record,
          details: { itsm_ticket_id: ticket.id }
        )

        record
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

    def locked
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        yield
      end
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def event!(policy, action, rationale, record: nil, details: {})
      EnterpriseEscalationEvent.create!(
        enterprise_escalation_policy: policy,
        enterprise_escalation_record: record,
        actor: @actor,
        action: action,
        rationale: rationale,
        details: details,
        occurred_at: Time.current
      )
    end
  end
end
