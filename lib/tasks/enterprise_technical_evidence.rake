namespace :enterprise_monitoring do
  desc "Read-only enterprise technical evidence assessment"
  task technical_evidence: :environment do
    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    report = Cmdb::TechnicalEvidenceReport.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report.except(:resources))

    if ENV["EVIDENCE_OUTPUT"].present?
      File.open(
        ENV.fetch("EVIDENCE_OUTPUT"),
        File::WRONLY | File::CREAT | File::EXCL,
        0600
      ) do |file|
        file.write(JSON.pretty_generate(report))
      end
    end
  end
end
