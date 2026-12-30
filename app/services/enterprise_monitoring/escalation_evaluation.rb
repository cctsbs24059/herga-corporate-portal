module EnterpriseMonitoring
  class EscalationEvaluation
    SEVERITY_RANK = {
      "Low" => 1,
      "Medium" => 2,
      "High" => 3,
      "Critical" => 4
    }.freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def self.qualifies?(severity:, minimum_severity:)
      actual = SEVERITY_RANK[severity]
      minimum = SEVERITY_RANK[minimum_severity]

      actual.present? &&
        minimum.present? &&
        actual >= minimum
    end

    def preview(policy_id:)
      policy = EnterpriseEscalationPolicy.find(policy_id)

      return [] unless policy.active?

      report = EnterpriseCorrelation.new.call

      eligible = report.fetch(:alert_details).select do |item|
        next false unless item[:disposition] == "Actionable"

        alert = EnterpriseMonitoringAlert.find(item[:alert_id])
        rule = alert.enterprise_alert_rule
        target = rule.enterprise_monitoring_target

        target.active? &&
          target.enterprise_monitoring_profile.active? &&
          rule.active? &&
          Health.eligible_ci?(target.cmdb_configuration_item) &&
          self.class.qualifies?(
            severity: item[:severity],
            minimum_severity: policy.minimum_severity
          )
      end

      eligible
        .group_by { |item| item[:configuration_item_id] }
        .values
        .select do |items|
          items.size >= policy.minimum_alert_count
        end
        .flatten
    end

    def evaluate!(policy_id:)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: :manage
      )

      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        policy = EnterpriseEscalationPolicy.lock.find(policy_id)

        unless policy.active?
          raise EscalationManagement::WorkflowConflict,
            "Escalation policy is inactive"
        end

        created = 0
        existing = 0

        candidates = preview(policy_id: policy.id)

        candidates.each do |candidate|
          record = EnterpriseEscalationRecord.find_or_initialize_by(
            enterprise_escalation_policy_id: policy.id,
            enterprise_monitoring_alert_id: candidate[:alert_id]
          )

          if record.persisted?
            existing += 1
            next
          end

          record.assign_attributes(
            cmdb_configuration_item_id:
              candidate[:configuration_item_id],
            registered_by: @actor,
            status: "PendingReview",
            rationale:
              "Alert satisfies independently approved escalation policy",
            evaluated_at: Time.current
          )

          record.save!

          EnterpriseEscalationEvent.create!(
            enterprise_escalation_policy: policy,
            enterprise_escalation_record: record,
            actor: @actor,
            action: "EscalationRegistered",
            rationale: record.rationale,
            details: {
              alert_id: candidate[:alert_id],
              severity: candidate[:severity]
            },
            occurred_at: Time.current
          )

          created += 1
        end

        {
          policy_id: policy.id,
          candidates: candidates.size,
          created: created,
          existing: existing,
          automatic_incident_creation: false
        }
      end
    end
  end
end
