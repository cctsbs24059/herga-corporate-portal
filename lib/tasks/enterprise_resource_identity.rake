require "json"

namespace :enterprise_monitoring do
  desc "Generate read-only enterprise resource identity register"
  task resource_identity_register: :environment do
    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))
    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    output = ENV.fetch("IDENTITY_OUTPUT")

    report = ApplicationRecord.transaction(
      isolation: :repeatable_read
    ) do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      Cmdb::EnterpriseResourceIdentityRegister.new(
        actor: actor,
        roles: roles
      ).call
    end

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
