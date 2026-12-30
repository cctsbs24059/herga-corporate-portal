namespace :enterprise_monitoring do
  desc "Assess enterprise dependency lifecycle readiness without mutations"
  task enterprise_dependency_readiness: :environment do
    require "json"
    require "fileutils"

    raise "Development environment required" unless
      Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    output_directory = ENV.fetch("OUTPUT_DIRECTORY")

    raise "Output directory missing" unless
      File.directory?(output_directory)

    ApplicationRecord.transaction(isolation: :repeatable_read) do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      report = Cmdb::EnterpriseDependencyReadiness.new(
        actor: actor,
        roles: roles
      ).call

      File.write(
        File.join(
          output_directory,
          "enterprise_dependency_readiness.json"
        ),
        JSON.pretty_generate(report)
      )

      File.write(
        File.join(
          output_directory,
          "enterprise_dependency_readiness_summary.json"
        ),
        JSON.pretty_generate(report.fetch(:summary))
      )

      puts JSON.pretty_generate(report.fetch(:summary))
      puts "Automatic CI activation: DISABLED"
      puts "Automatic dependency approval: DISABLED"
    end
  end
end
