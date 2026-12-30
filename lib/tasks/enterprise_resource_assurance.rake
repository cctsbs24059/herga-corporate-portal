require "json"
require "csv"

namespace :enterprise_monitoring do
  desc "Generate read-only enterprise resource assurance reports"
  task resource_assurance: :environment do
    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    directory = ENV.fetch("OUTPUT_DIRECTORY")

    abort "Output directory missing" unless
      File.directory?(directory)

    report = ApplicationRecord.transaction(
      isolation: :repeatable_read
    ) do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      Cmdb::EnterpriseResourceAssurance.new(
        actor: actor,
        roles: roles
      ).call
    end

    write = lambda do |name, content|
      File.open(
        File.join(directory, name),
        File::WRONLY | File::CREAT | File::EXCL,
        0600
      ) do |file|
        file.write(content)
      end
    end

    write.call(
      "enterprise_resource_assurance.json",
      JSON.pretty_generate(report)
    )

    write.call(
      "enterprise_resource_assurance_summary.json",
      JSON.pretty_generate(report.fetch(:summary))
    )

    safe = lambda do |value|
      text = value.to_s

      if text.match?(/\A[\s\uFEFF]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]/)
        "'#{text}"
      else
        text
      end
    end

    csv = CSV.generate do |output|
      output << %w[
        configuration_item_id
        configuration_item_name
        resource_types
        lifecycle_status
        classification
        blockers
        eligible_for_activation_review
      ]

      report.fetch(:resources).each do |row|
        output << [
          row.fetch(:configuration_item_id),
          safe.call(row.fetch(:configuration_item_name)),
          safe.call(row.fetch(:resource_types).join("; ")),
          safe.call(row.fetch(:lifecycle_status)),
          safe.call(row.fetch(:classification)),
          safe.call(row.fetch(:blockers).join("; ")),
          row.fetch(:eligible_for_activation_review)
        ]
      end
    end

    write.call(
      "resource_exception_register.csv",
      csv
    )

    puts JSON.pretty_generate(report.fetch(:summary))
  end
end
