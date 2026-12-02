require "json"

namespace :infrastructure_targets do
  desc "Register an explicitly authorised infrastructure target"
  task register: :environment do
    abort "Development environment required" unless Rails.env.development?

    hostname = ENV.fetch("HOSTNAME_TARGET").strip.downcase
    protocol = ENV.fetch("PROTOCOL", "SSH")
    port = Integer(ENV.fetch("PORT", "22"))

    target = InfrastructureDiscoveryTarget.find_or_initialize_by(
      hostname: hostname,
      protocol: protocol,
      port: port
    )

    if target.persisted? && target.status == "Retired"
      abort "Retired targets require explicit lifecycle review"
    end

    target.target_type = ENV.fetch("TARGET_TYPE", "Linux Server")
    target.status = "Active"

    target.discovery_enabled =
      ENV.fetch("ENABLE_DISCOVERY", "false") == "true"

    if ENV["ASSET_ID"].present?
      target.infrastructure_asset =
        InfrastructureAsset.find(ENV.fetch("ASSET_ID"))
    end

    target.save!

    puts "Target ID: #{target.id}"
    puts "Hostname: #{target.hostname}"
    puts "Protocol: #{target.protocol}"
    puts "Port: #{target.port}"
    puts "Target type: #{target.target_type}"
    puts "Discovery enabled: #{target.discovery_enabled}"
    puts "Registration: PASS"
  end

  desc "List registered infrastructure discovery targets"
  task inventory: :environment do
    puts "Registered targets: #{InfrastructureDiscoveryTarget.count}"
    puts "Enabled targets: #{InfrastructureDiscoveryTarget.enabled.count}"

    InfrastructureDiscoveryTarget.order(:hostname).each do |target|
      puts [
        target.id,
        target.hostname,
        target.target_type,
        target.protocol,
        target.port,
        target.status,
        target.discovery_enabled,
        target.infrastructure_asset_id
      ].join(" | ")
    end
  end

  desc "List existing infrastructure assets for Linux target review"
  task candidates: :environment do
    InfrastructureAsset.where.not(status: "Retired")
      .order(:hostname).each do |asset|

      os = asset.operating_system.to_s

      next unless os.match?(
        /linux|ubuntu|debian|fedora|centos|suse|rocky|almalinux|red hat/i
      )

      puts [
        asset.id,
        asset.hostname,
        asset.fqdn,
        asset.ip_address,
        asset.operating_system,
        asset.asset_type
      ].join(" | ")
    end
  end

  desc "Export explicitly enabled Linux SSH targets"
  task export_linux: :environment do
    targets = InfrastructureDiscoveryTarget.enabled.linux
      .where(protocol: "SSH").order(:id)

    payload = targets.map do |target|
      {
        target_id: target.id,
        hostname: target.hostname,
        port: target.port,
        infrastructure_asset_id: target.infrastructure_asset_id
      }
    end

    File.write(
      ENV.fetch("OUTPUT"),
      JSON.pretty_generate(payload)
    )

    puts "Linux targets exported: #{payload.size}"
    puts "Output: #{ENV.fetch('OUTPUT')}"
  end
end
