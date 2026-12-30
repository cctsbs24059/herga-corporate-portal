namespace :enterprise_monitoring do
  desc "Report enterprise operational command centre intelligence"
  task command_centre: :environment do
    require "json"

    actor = User.find(
      Integer(ENV.fetch("ACTOR_ID"))
    )

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :read
    )

    puts JSON.pretty_generate(
      EnterpriseMonitoring::CommandCentre.new.call
    )
  end
end
