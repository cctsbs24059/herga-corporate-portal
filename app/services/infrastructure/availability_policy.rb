# frozen_string_literal: true

module Infrastructure
  module AvailabilityPolicy
    WORKSTATIONS = [ "Windows Workstation", "Linux Workstation", "macOS Workstation" ].freeze
    OVERRIDES = %w[Inherit Enabled Excluded].freeze

    def self.eligible?(asset)
      return false unless asset
      return false if asset.status == "Retired"
      case asset.availability_monitoring_override
      when "Enabled" then true
      when "Excluded" then false
      when "Inherit" then !WORKSTATIONS.include?(asset.asset_type)
      else false
      end
    end

    def self.scope(relation = InfrastructureAsset.all)
      relation.where.not(status: "Retired").where(
        "infrastructure_assets.availability_monitoring_override = :enabled OR " +
        "(infrastructure_assets.availability_monitoring_override = :inherit AND " +
        "infrastructure_assets.asset_type NOT IN (:workstations))",
        enabled: "Enabled", inherit: "Inherit", workstations: WORKSTATIONS
      )
    end

    def self.reason(asset)
      return "Retired asset" if asset.status == "Retired"
      return "Explicitly enabled" if asset.availability_monitoring_override == "Enabled"
      return "Explicitly excluded" if asset.availability_monitoring_override == "Excluded"
      return "Workstation excluded by default" if WORKSTATIONS.include?(asset.asset_type)
      return "Invalid monitoring override" unless asset.availability_monitoring_override == "Inherit"
      "Included by asset classification"
    end

    # Keep historical observations, including manual checks, without treating
    # diagnostics performed while excluded as routine availability evidence.
    def self.current_results(asset, relation = InfrastructureConnectivityResult.all)
      relation = relation.where(infrastructure_asset_id: asset.id, availability_eligible: true)
      if asset.availability_policy_changed_at
        relation = relation.where("checked_at >= ?", asset.availability_policy_changed_at)
      end
      relation
    end

    def self.current_asset_snapshot(relation = scope)
      relation.where("availability_policy_changed_at IS NULL OR last_connectivity_check_at >= availability_policy_changed_at")
    end

    def self.current_incidents
      relation = InfrastructureIncident.all
      relation.where.not(incident_type: InfrastructureIncident::TYPE_ICMP).or(
        relation.where(infrastructure_asset_id: scope.select(:id))
      )
    end

    def self.current_alerts
      InfrastructureAvailabilityAlert.where(infrastructure_asset_id: scope.select(:id))
    end
  end
end
