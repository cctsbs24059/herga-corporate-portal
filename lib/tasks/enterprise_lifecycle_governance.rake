require "json"

namespace :enterprise_monitoring do
  desc "Assess enterprise configuration lifecycle evidence"
  task lifecycle_assessment: :environment do
    raise "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    report = Cmdb::LifecycleAssessment.new(
      actor: actor,
      roles: roles
    ).call

    puts JSON.pretty_generate(report)
  end

  desc "Preview an authenticated configuration lifecycle review batch"
  task lifecycle_review_preview: :environment do
    raise "Development environment required" unless Rails.env.development?

    actor = User.find(Integer(ENV.fetch("ACTOR_ID"), 10))
    roles = ActiveDirectoryAuthenticator.current_roles(actor.username)

    ids = ENV.fetch("CI_IDS").split(",")

    report = Cmdb::LifecycleBulkReview.new(
      actor: actor,
      roles: roles
    ).preview(configuration_item_ids: ids)

    puts JSON.pretty_generate(report)
  end
end
