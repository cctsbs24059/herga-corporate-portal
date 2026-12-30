namespace :infrastructure_configurations do
  desc "Import enterprise service configuration observations"
  task import: :environment do
    abort "Development environment required" unless Rails.env.development?

    run = InfrastructureServices::ConfigurationImporter.new(
      path: ENV.fetch("FILE"),
      collector_name: ENV.fetch("COLLECTOR")
    ).call

    puts "Configuration discovery run: #{run.id}"
    puts "Execution identifier: #{run.execution_identifier}"
    puts "Status: #{run.status}"
    puts "Targets: #{run.targets_total}"
    puts "Successful: #{run.targets_successful}"
    puts "Partial: #{run.targets_partial}"
    puts "Failed: #{run.targets_failed}"
    puts "Quarantined: #{run.targets_quarantined}"
    puts "Resources observed: #{run.resources_observed}"
    puts "Resources reconciled: #{run.resources_reconciled}"
    puts "Resources quarantined: #{run.resources_quarantined}"
  end

  desc "Display enterprise configuration resource inventory"
  task inventory: :environment do
    puts "Configuration runs: #{InfrastructureConfigurationRun.count}"

    puts "Observations: #{InfrastructureConfigurationObservation.count}"

    puts "Quarantined observations: " \
      "#{InfrastructureConfigurationObservation.quarantined.count}"

    puts "Configuration resources: " \
      "#{InfrastructureConfigurationResource.count}"

    puts

    InfrastructureConfigurationResource.group(
      :resource_type
    ).count.sort.each do |type, count|
      family = InfrastructureConfigurationResource::RESOURCE_FAMILIES.fetch(type)

      puts "#{family} | #{type} | #{count}"
    end
  end

  desc "Display quarantined infrastructure observations"
  task quarantine: :environment do
    InfrastructureConfigurationObservation.quarantined.order(
      :target_hostname
    ).each do |observation|
      puts [
        observation.target_hostname,
        observation.reported_fqdn,
        observation.identity_status,
        "Resources=#{observation.resources.size}"
      ].join(" | ")
    end
  end
end
