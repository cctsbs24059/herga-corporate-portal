namespace :cmdb do
  desc "Display enterprise CMDB reconciliation health"
  task health: :environment do
    result = Cmdb::ReconciliationHealth.call

    puts "ENTERPRISE CMDB RECONCILIATION HEALTH"
    puts "-" * 60

    puts "Overall health: #{result.fetch(:health)}"
    puts "Assessed at: #{result.fetch(:assessed_at)}"

    result.fetch(:systems).each do |system|
      puts
      puts "Source system: #{system.fetch(:source_system)}"
      puts "Health: #{system.fetch(:health)}"
      puts "Latest status: #{system[:latest_status] || 'None'}"
      puts "Last successful: #{system[:last_successful_at] || 'Never'}"
      puts "Age seconds: #{system[:age_seconds] || 'Unknown'}"
      puts "Records examined: #{system.fetch(:records_examined)}"
      puts "Records failed: #{system.fetch(:records_failed)}"
    end

    puts
    puts "Configuration items: #{result.fetch(:configuration_items)}"
    puts "Source references: #{result.fetch(:source_references)}"
    puts "Reconciliation runs: #{result.fetch(:reconciliation_runs)}"
    puts "Error events: #{result.fetch(:error_events)}"

    puts
    puts "Queue adapter: #{ActiveJob::Base.queue_adapter.class.name}"

    scheduled =
      ENV["HERGA_CMDB_SCHEDULED_RECONCILIATION"] == "true"

    discovery =
      ENV["HERGA_CMDB_DISCOVERY_RECONCILIATION"] == "true"

    puts "Scheduled reconciliation enabled: #{scheduled}"
    puts "Discovery reconciliation enabled: #{discovery}"
  end

  desc "Evaluate reconciliation eligibility without enqueueing"
  task reconciliation_policy: :environment do
    trigger = ENV.fetch("TRIGGER", "Manual")
    force = ENV["FORCE"] == "YES"

    result = Cmdb::ReconciliationPolicy.call(
      trigger: trigger,
      force: force
    )

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Enqueue controlled enterprise CMDB reconciliation"
  task enqueue_reconciliation: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = Cmdb::ReconciliationStarter.call(
      trigger: ENV.fetch("TRIGGER", "Manual"),
      force: ENV["FORCE"] == "YES"
    )

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Execute the reconciliation job synchronously"
  task run_reconciliation_job: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = CmdbReconciliationJob.perform_now(
      trigger: "Manual",
      force: ENV["FORCE"] == "YES"
    )

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Display persistent reconciliation exceptions"
  task reconciliation_exceptions: :environment do
    events = CmdbReconciliationEvent.where(
      severity: [ "Warning", "Error" ]
    ).order(
      occurred_at: :desc,
      id: :desc
    ).limit(100)

    puts "CMDB RECONCILIATION EXCEPTIONS"
    puts "-" * 60

    events.each do |event|
      puts [
        event.occurred_at,
        event.severity,
        event.event_type,
        event.source_record_type,
        event.source_record_id,
        event.message
      ].join(" | ")
    end

    puts
    puts "Displayed exceptions: #{events.size}"
  end
end
