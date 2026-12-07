namespace :enterprise_monitoring do
  desc "Report authenticated Microsoft resource evidence"
  task authenticated_resource_assurance: :environment do
    abort "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID")))

    roles = ActiveDirectoryAuthenticator.current_roles(
      actor.username
    )

    report = Cmdb::AuthenticatedResourceAssurance.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report.fetch(:summary))

    if ENV["OUTPUT_FILE"].present?
      File.open(
        ENV.fetch("OUTPUT_FILE"),
        File::WRONLY | File::CREAT | File::EXCL,
        0600
      ) do |file|
        file.write(JSON.pretty_generate(report))
      end
    end
  end
end
