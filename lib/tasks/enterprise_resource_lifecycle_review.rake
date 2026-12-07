require "json"

namespace :enterprise_monitoring do
  desc "Generate a read-only authenticated resource lifecycle review"

  task resource_lifecycle_review: :environment do
    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    output = ENV.fetch("OUTPUT_FILE")

    report = nil

    ApplicationRecord.transaction(isolation: :repeatable_read) do
      ApplicationRecord.connection.execute(
        "SET TRANSACTION READ ONLY"
      )

      report = Cmdb::ResourceLifecycleReview.new(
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
    puts "Review digest: #{report.fetch(:review_digest)}"
    puts "Lifecycle changes performed: NONE"
  end
end
