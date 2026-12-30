require "json"
require "csv"

namespace :enterprise_monitoring do
  desc "Reconcile enterprise dependency source identities without mutations"
  task dependency_source_reconciliation: :environment do
    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = Array(
      ActiveDirectoryAuthenticator.current_roles(actor.username)
    ).map(&:to_s)

    abort "Portal administrator required" unless roles.include?("portal_admin")

    output_directory = File.expand_path(
      ENV.fetch("OUTPUT_DIRECTORY")
    )

    abort "Output directory missing" unless Dir.exist?(output_directory)

    result = nil

    ApplicationRecord.transaction do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      result = Cmdb::DependencySourceReconciliation.new.call
    end

    File.write(
      File.join(output_directory, "dependency_source_reconciliation.json"),
      JSON.pretty_generate(result)
    )

    File.write(
      File.join(output_directory, "dependency_source_summary.json"),
      JSON.pretty_generate(result.fetch(:summary))
    )

    rows = result.fetch(:dependencies)

    CSV.open(
      File.join(output_directory, "dependency_source_register.csv"),
      "wb"
    ) do |csv|
      headers = rows.first&.keys || []
      csv << headers

      rows.each do |row|
        csv << headers.map do |key|
          value = row[key]

          if value.is_a?(String) &&
             value.match?(/\A[\s\uFEFF]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]/)
            "'" + value
          else
            value
          end
        end
      end
    end

    puts JSON.pretty_generate(result.fetch(:summary))
    puts "Automatic CI activation: DISABLED"
    puts "Automatic dependency approval: DISABLED"
  end
end
