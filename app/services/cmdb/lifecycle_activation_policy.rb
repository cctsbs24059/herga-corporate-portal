module Cmdb
  class LifecycleActivationPolicy
    VERSION = "1.0".freeze

    def self.assess(
      lifecycle_status:,
      retired:,
      identity_verified:,
      authoritative_asset:,
      current_evidence:,
      conflicting_evidence:
    )
      blockers = []

      blockers << "Lifecycle must be Unknown" unless
        lifecycle_status == "Unknown"

      blockers << "Retired configuration item" if retired

      blockers << "Source identity not verified" unless
        identity_verified

      blockers << "Authoritative infrastructure asset not verified" unless
        authoritative_asset

      blockers << "Current authenticated Microsoft evidence missing" unless
        current_evidence

      blockers << "Conflicting source evidence" if
        conflicting_evidence

      {
        eligible: blockers.empty?,
        blockers: blockers,
        proposed_status: blockers.empty? ? "Active" : nil,
        automatic_activation_authorised: false
      }
    end
  end
end
