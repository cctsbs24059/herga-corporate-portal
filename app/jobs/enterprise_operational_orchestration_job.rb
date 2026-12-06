class EnterpriseOperationalOrchestrationJob < ApplicationJob
  queue_as :default

  def perform(actor_id)
    actor = User.find(actor_id)

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :manage
    )

    unless ENV["HERGA_OPERATIONAL_ORCHESTRATION_ENABLED"] == "true"
      return {
        status: "Disabled",
        automatic_incident_creation: false
      }
    end

    results = {
      status: "Completed",
      alert_evaluations: Hash.new(0),
      escalation_candidates: 0,
      escalation_records_created: 0,
      failures: [],
      automatic_incident_creation: false
    }

    alert_management = EnterpriseMonitoring::AlertManagement.new(
      actor: actor,
      roles: roles
    )

    EnterpriseAlertRule.where(active: true).find_each do |rule|
      begin
        result = alert_management.evaluate!(
          rule_id: rule.id
        )

        results[:alert_evaluations][result.to_s] += 1
      rescue StandardError => error
        Rails.logger.error(
          "Operational alert evaluation failed: " \
          "rule=#{rule.id} error=#{error.class.name}"
        )

        results[:failures] << {
          component: "AlertEvaluation",
          record_id: rule.id,
          error: error.class.name
        }
      end
    end

    evaluator = EnterpriseMonitoring::EscalationEvaluation.new(
      actor: actor,
      roles: roles
    )

    EnterpriseEscalationPolicy.active.find_each do |policy|
      begin
        result = evaluator.evaluate!(
          policy_id: policy.id
        )

        results[:escalation_candidates] += result[:candidates]
        results[:escalation_records_created] += result[:created]
      rescue StandardError => error
        Rails.logger.error(
          "Operational escalation failed: " \
          "policy=#{policy.id} error=#{error.class.name}"
        )

        results[:failures] << {
          component: "EscalationEvaluation",
          record_id: policy.id,
          error: error.class.name
        }
      end
    end

    if results[:failures].any?
      results[:status] = "Partial"
    end

    results[:collector_health] =
      EnterpriseMonitoring::CollectorHealth.new(
        actor: actor,
        roles: roles
      ).call.except(:records)

    Rails.logger.info(
      "Enterprise operational orchestration: #{results.to_json}"
    )

    results
  end
end
