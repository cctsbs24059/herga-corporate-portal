namespace :enterprise_monitoring do
  desc "Import an authenticated collector evidence file"

  task submit: :environment do
    require "json"

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    file = ENV.fetch("FILE")

    raise "Evidence file exceeds permitted size" if
      File.size(file) > EnterpriseMonitoring::CollectorGateway::MAX_BYTES

    raw = File.binread(file)

    execution = EnterpriseMonitoring::CollectorGateway.new(
      actor: actor,
      roles: roles
    ).submit!(
      collector_code: ENV.fetch("COLLECTOR"),
      target_id: Integer(ENV.fetch("TARGET_ID"), 10),
      timestamp: ENV.fetch("SIGNED_AT"),
      signature: ENV.fetch("SIGNATURE"),
      content: raw
    )

    puts JSON.pretty_generate(
      execution_id: execution.execution_id,
      samples: execution.sample_count,
      submitted_events: execution.event_count,
      received_at: execution.received_at
    )
  end
end
