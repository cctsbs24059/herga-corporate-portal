require "json"

namespace :enterprise_monitoring do
  desc "Generate authorised executive operational intelligence"
  task executive_intelligence: :environment do
    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    report = EnterpriseMonitoring::ExecutiveIntelligence.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end
end
