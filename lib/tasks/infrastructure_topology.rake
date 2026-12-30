namespace :infrastructure_topology do
  desc "Export Hyper-V and clustering discovery targets"
  task export_targets: :environment do
    types = InfrastructureServiceType.where(
      code: %w[hyperv failover_cluster]
    )

    instances = InfrastructureServiceInstance.where(
      infrastructure_service_type: types
    ).includes(
      :infrastructure_asset,
      :infrastructure_service_type
    )

    targets = {}

    instances.each do |instance|
      asset = instance.infrastructure_asset

      next if asset.status == "Retired"
      next if asset.fqdn.blank?

      name = asset.fqdn.downcase

      targets[name] ||= {
        target: name,
        hyperv: false,
        cluster: false
      }

      case instance.infrastructure_service_type.code
      when "hyperv"
        targets[name][:hyperv] = true
      when "failover_cluster"
        targets[name][:cluster] = true
      end
    end

    abort "No topology targets" if targets.empty?

    output = Pathname.new(ENV.fetch("OUTPUT"))

    output.write(
      JSON.pretty_generate(targets.values)
    )

    puts "Unique topology targets: #{targets.size}"
    puts "Hyper-V targets: #{targets.values.count { |t| t[:hyperv] }}"
    puts "Cluster targets: #{targets.values.count { |t| t[:cluster] }}"
    puts "Output: #{output}"
  end

  desc "Import virtualisation topology"
  task import: :environment do
    run = InfrastructureServices::TopologyImporter.new(
      path: ENV.fetch("FILE"),
      collector_name: ENV.fetch("COLLECTOR")
    ).call

    puts "Run ID: #{run.id}"
    puts "Status: #{run.status}"
    puts "Targets: #{run.targets_total}"
    puts "Successful: #{run.targets_successful}"
    puts "Partial: #{run.targets_partial}"
    puts "Failed: #{run.targets_failed}"
    puts "Unmatched: #{run.targets_unmatched}"

    InfrastructureTopologyResource.group(:resource_type).count.each do |type, count|
      puts "#{type}: #{count}"
    end
  end
end
