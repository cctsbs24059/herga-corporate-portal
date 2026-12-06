namespace :enterprise_monitoring do
  desc "Report enterprise operational automation readiness"
  task automation_readiness: :environment do
    require "json"

    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = EnterpriseMonitoring::AutomationReadiness.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end
end
