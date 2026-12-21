namespace :infrastructure_services do
  desc "Install infrastructure service catalogue"
  task catalogue: :environment do
    InfrastructureServices::Catalogue.install!

    puts "Service types: #{InfrastructureServiceType.count}"
  end

  desc "Register a Windows discovery collector"
  task register_collector: :environment do
    name = ENV.fetch("COLLECTOR")

    collector = InfrastructureDiscoveryCollector.find_or_initialize_by(
      name: name
    )

    if collector.new_record?
      collector.assign_attributes(
        collector_type: "WindowsPowerShell",
        status: "Active"
      )
      collector.save!
    end

    puts "Collector: #{collector.name}"
    puts "Status: #{collector.status}"
  end

  desc "Export Windows Server discovery targets"
  task export_targets: :environment do
    assets = InfrastructureAsset.where(
      asset_type: "Windows Server"
    ).where.not(
      status: "Retired"
    ).where.not(
      fqdn: [ nil, "" ]
    ).order(:fqdn)

    output = Pathname.new(ENV.fetch("OUTPUT"))

    output.write(
      assets.pluck(:fqdn).map(&:downcase).uniq.join("\n") + "\n"
    )

    puts "Exported targets: #{assets.count}"
    puts "Output: #{output}"
  end

  desc "Import Windows infrastructure discovery observations"
  task import: :environment do
    run = InfrastructureServices::WindowsObservationImporter.new(
      path: ENV.fetch("FILE"),
      collector_name: ENV.fetch("COLLECTOR")
    ).call

    puts "Discovery run: #{run.id}"
    puts "Status: #{run.status}"
    puts "Targets: #{run.targets_total}"
    puts "Successful: #{run.targets_successful}"
    puts "Partial: #{run.targets_partial}"
    puts "Failed: #{run.targets_failed}"
    puts "Unmatched: #{run.targets_unmatched}"
    puts "Service instances: #{InfrastructureServiceInstance.count}"
  end
end
