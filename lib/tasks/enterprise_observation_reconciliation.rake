require "json"

namespace :enterprise_monitoring do
  desc "Read-only resource observation reconciliation"
  task observation_reconciliation: :environment do
    abort "Development environment required" unless
      Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"))
    )

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = nil

    ApplicationRecord.transaction(isolation: :repeatable_read) do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      report = Cmdb::ResourceObservationReconciliation.new(
        actor: actor,
        roles: roles,
        directory: ENV.fetch("COLLECTION")
      ).call
    end

    output = ENV.fetch("EVIDENCE_OUTPUT")

    File.open(
      output,
      File::WRONLY | File::CREAT | File::EXCL,
      0600
    ) do |file|
      file.write(JSON.pretty_generate(report))
    end

    puts JSON.pretty_generate(report.fetch(:summary))
  end
end
