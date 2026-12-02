namespace :cmdb do
  desc "Preview enterprise CI reconciliation without retaining records"
  task reconciliation_preview: :environment do
    result = Cmdb::Reconciler.call(dry_run: true)

    Cmdb::ReconciliationSummary.call(result)

    abort "Preview contains reconciliation failures" unless
      result.fetch(:records_failed).zero?
  end

  desc "Reconcile enterprise discovery sources into the CMDB"
  task reconcile: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = Cmdb::Reconciler.call(dry_run: false)

    Cmdb::ReconciliationSummary.call(result)

    abort "Reconciliation completed with failures" unless
      result.fetch(:records_failed).zero?
  end

  desc "Display canonical configuration item classifications"
  task classifications: :environment do
    puts "CANONICAL CONFIGURATION ITEM CLASSIFICATIONS"
    puts "-" * 60

    CmdbConfigurationItem.joins(:cmdb_ci_type)
      .group("cmdb_ci_types.category", "cmdb_ci_types.name")
      .count.sort.each do |(category, name), count|
        puts "#{category} | #{name}: #{count}"
      end

    puts
    puts "Canonical configuration items: #{CmdbConfigurationItem.count}"
    puts "Source references: #{CmdbSourceReference.count}"
  end
end
