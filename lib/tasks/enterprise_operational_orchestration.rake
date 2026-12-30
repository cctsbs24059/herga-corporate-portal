namespace :enterprise_monitoring do
  desc "Report authenticated collector evidence freshness"
  task collector_health: :environment do
    require "json"

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = EnterpriseMonitoring::CollectorHealth.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end

  desc "Queue controlled operational orchestration"
  task orchestrate: :environment do
    abort "Operational orchestration disabled" unless
      ENV["HERGA_OPERATIONAL_ORCHESTRATION_ENABLED"] == "true"

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    EnterpriseMonitoring::Authorization.authorize!(
      actor: actor,
      roles: roles,
      permission: :manage
    )

    job = EnterpriseOperationalOrchestrationJob.perform_later(
      actor.id
    )

    abort "Job was not enqueued" unless
      job && job.successfully_enqueued?

    puts "Operational orchestration job: #{job.job_id}"
  end
end
