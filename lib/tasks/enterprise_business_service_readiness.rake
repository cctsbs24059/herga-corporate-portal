require "json"

namespace :enterprise_monitoring do
  desc "Generate authorised business service governance readiness report"
  task business_service_readiness: :environment do
    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = EnterpriseMonitoring::BusinessServiceReadiness.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end
end
