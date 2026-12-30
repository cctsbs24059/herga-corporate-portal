namespace :cmdb do
  desc "Display enterprise governance completeness"
  task governance_summary: :environment do
    Cmdb::GovernanceSummary.print_result(
      Cmdb::GovernanceSummary.call
    )
  end

  desc "Display recent governance audit events"
  task governance_audit: :environment do
    scope = CmdbGovernanceEvent.recent

    if ENV["CI_ID"].present?
      scope = scope.where(
        subject_type: "CmdbConfigurationItem",
        subject_id: Integer(ENV.fetch("CI_ID"))
      )
    end

    scope.limit(100).each do |event|
      puts [
        event.id,
        event.occurred_at.iso8601,
        "Actor=#{event.actor_id}",
        event.subject_type,
        event.subject_id,
        event.action
      ].join(" | ")
    end

    puts "Matching governance events: #{scope.count}"
  end

  desc "Display nonretired CIs with incomplete governance"
  task governance_exceptions: :environment do
    scope = CmdbConfigurationItem.where.not(
      status: "Retired"
    ).where(
      "owner IS NULL OR BTRIM(owner) = '' OR " \
      "support_group IS NULL OR BTRIM(support_group) = '' OR " \
      "criticality = ? OR environment = ?",
      "Unknown",
      "Unknown"
    )

    scope.includes(:cmdb_ci_type).order(:id).limit(100).each do |item|
      puts [
        item.id,
        item.name,
        item.cmdb_ci_type.code,
        item.status,
        item.criticality,
        item.environment,
        "Owner=#{item.owner.present? ? 'Assigned' : 'Missing'}",
        "Support=#{item.support_group.present? ? 'Assigned' : 'Missing'}"
      ].join(" | ")
    end

    puts "Matching governance exceptions: #{scope.count}"
    puts "Displayed exceptions: #{[ scope.count, 100 ].min}"
  end
end
