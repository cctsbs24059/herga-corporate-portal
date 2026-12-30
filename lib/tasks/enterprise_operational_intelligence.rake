namespace :enterprise_monitoring do
  desc "Generate development operational intelligence report"
  task intelligence: :environment do
    require "json"

    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = EnterpriseMonitoring::OperationalIntelligence.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end
end
