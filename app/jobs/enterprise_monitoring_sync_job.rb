class EnterpriseMonitoringSyncJob < ApplicationJob
  queue_as :default

  def perform(profile_id, actor_id)
    actor = User.find(actor_id)

    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :manage
    )

    result = EnterpriseMonitoring::BulkManagement.new(
      actor: actor,
      roles: roles
    ).synchronise!(profile_id: profile_id)

    Rails.logger.info(
      "[EnterpriseMonitoringSyncJob] " \
      "profile=#{profile_id} " \
      "processed=#{result[:processed]} " \
      "successful=#{result[:successful]} " \
      "failed=#{result[:failed]}"
    )

    if result[:failed].positive?
      Rails.logger.warn(
        "[EnterpriseMonitoringSyncJob] " \
        "Partial synchronisation: #{result[:failures].to_json}"
      )
    end

    result
  end
end
