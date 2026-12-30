# frozen_string_literal: true

module InfrastructureServices
  class DiscoveryCoverage
    def call
      windows_assets = InfrastructureAsset
        .where(asset_type: "Windows Server")
        .where.not(status: "Retired")

      service_asset_ids = InfrastructureServiceObservation
        .where(status: [ "Successful", "Partial" ])
        .where.not(infrastructure_asset_id: nil)
        .distinct.pluck(:infrastructure_asset_id)

      configuration_asset_ids = InfrastructureConfigurationObservation
        .where(status: [ "Successful", "Partial" ])
        .where(identity_status: "Verified")
        .where.not(infrastructure_asset_id: nil)
        .distinct.pluck(:infrastructure_asset_id)

      topology_asset_ids = InfrastructureTopologyObservation
        .where(status: [ "Successful", "Partial" ])
        .where.not(infrastructure_asset_id: nil)
        .distinct.pluck(:infrastructure_asset_id)

      uncovered = windows_assets.where.not(id: service_asset_ids)

      {
        windows_servers: windows_assets.count,
        windows_service_coverage: windows_assets
          .where(id: service_asset_ids).count,
        windows_configuration_coverage: windows_assets
          .where(id: configuration_asset_ids).count,
        topology_covered_assets: InfrastructureAsset
          .where(id: topology_asset_ids)
          .where.not(status: "Retired").count,
        uncovered_windows_count: uncovered.count,
        uncovered_windows_assets: uncovered.order(:hostname).limit(100),
        latest_runs: latest_runs,
        enabled_ssh_targets: InfrastructureDiscoveryTarget
          .where(protocol: "SSH", discovery_enabled: true).count,
        enabled_snmp_targets: InfrastructureDiscoveryTarget
          .where(protocol: "SNMPv3", discovery_enabled: true).count
      }
    end

    private

    def latest_runs
      {
        "Windows Service Discovery" => InfrastructureServiceDiscoveryRun,
        "Virtualisation Discovery" => InfrastructureTopologyRun,
        "Enterprise Service Configuration" => InfrastructureConfigurationRun
      }.map do |label, model|
        run = model.order(created_at: :desc, id: :desc).first

        next unless run

        total = run.targets_total.to_i
        successful = run.targets_successful.to_i
        partial = run.targets_partial.to_i
        failed = run.targets_failed.to_i

        excluded =
          if run.respond_to?(:targets_quarantined)
            run.targets_quarantined.to_i
          else
            run.targets_unmatched.to_i
          end

        {
          label: label,
          run_id: run.id,
          status: run.status,
          total: total,
          successful: successful,
          partial: partial,
          failed: failed,
          excluded: excluded,
          usable_percentage: total.positive? ?
            ((successful + partial) * 100.0 / total).round(1) : 0.0,
          completed_at: run.completed_at
        }
      end.compact
    end
  end
end
