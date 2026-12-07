namespace :enterprise_monitoring do
  desc "Report historical resource performance and observed objectives"
  task performance_analytics: :environment do
    require "json"

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :read
    )

    report = EnterpriseMonitoring::PerformanceAnalytics.new(
      window_days: Integer(ENV.fetch("WINDOW_DAYS", "7"))
    ).call

    puts JSON.pretty_generate(report)
  end
end
