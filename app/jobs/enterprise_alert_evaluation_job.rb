class EnterpriseAlertEvaluationJob < ApplicationJob
  queue_as :default

  def perform(actor_id)
    actor = User.find(actor_id)

    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    management = EnterpriseMonitoring::AlertManagement.new(
      actor: actor, roles: roles
    )

    results = Hash.new(0)

    EnterpriseAlertRule.where(active: true).find_each do |rule|
      outcome = management.evaluate!(rule_id: rule.id)
      results[outcome] += 1
    end

    Rails.logger.info(
      "[EnterpriseAlertEvaluationJob] #{results.to_json}"
    )

    results
  end
end
