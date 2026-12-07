namespace :enterprise_monitoring do
  desc "Report enterprise Microsoft infrastructure analytics"
  task estate_analytics: :environment do
    require "json"

    raise "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :read
    )

    puts JSON.pretty_generate(
      EnterpriseMonitoring::EstateAnalytics.new.call
    )
  end
end
