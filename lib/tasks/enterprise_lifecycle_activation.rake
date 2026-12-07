require "json"

namespace :enterprise_monitoring do
  desc "Verify Microsoft configuration lifecycle evidence"
  task microsoft_lifecycle_verification: :environment do
    raise "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    rows = Cmdb::MicrosoftLifecycleVerification.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(
      configuration_items: rows,
      eligible_count: rows.count { |row| row[:eligible] },
      automatic_activation_authorised: false
    )
  end

  desc "Preview an explicitly selected Microsoft CI activation batch"
  task lifecycle_activation_preview: :environment do
    raise "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    result = Cmdb::LifecycleActivationBatch.new(
      actor: actor,
      roles: roles
    ).preview(
      configuration_item_ids: ENV.fetch("CI_IDS").split(",")
    )

    puts JSON.pretty_generate(result)
  end

  desc "Execute an explicitly approved and revalidated CI activation batch"
  task lifecycle_activation_execute: :environment do
    raise "Development environment required" unless Rails.env.development?

    unless ENV["HERGA_CI_ACTIVATION_ENABLED"] == "true"
      raise "Controlled lifecycle execution is disabled"
    end

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    result = Cmdb::LifecycleActivationBatch.new(
      actor: actor,
      roles: roles
    ).execute!(
      configuration_item_ids: ENV.fetch("CI_IDS").split(","),
      expected_review_digest: ENV.fetch("REVIEW_DIGEST"),
      rationale: ENV.fetch("RATIONALE"),
      confirmation: ENV.fetch("CONFIRMATION")
    )

    puts JSON.pretty_generate(result)
  end
end
