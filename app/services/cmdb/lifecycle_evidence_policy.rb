module Cmdb
  class LifecycleEvidencePolicy
    VERSION = "1.0".freeze

    SOURCE_TYPES = {
      "InfrastructureAsset" => "Infrastructure",
      "DirectoryDomainController" => "ActiveDirectory",
      "DirectoryForest" => "ActiveDirectory",
      "DirectoryDomain" => "ActiveDirectory",
      "DirectoryTrust" => "ActiveDirectory",
      "InfrastructureTopologyResource" => "Virtualisation",
      "InfrastructureServiceInstance" => "InfrastructureServices",
      "InfrastructureConfigurationResource" => "EnterpriseConfiguration"
    }.freeze

    EXCLUDED_SOURCE_STATES = %w[
      retired deleted decommissioned inactive disabled
    ].freeze

    MAXIMUM_EVIDENCE_AGE = 86_400

    def self.assess(
      lifecycle_status:,
      retired:,
      references:,
      telemetry:,
      now:
    )
      references = Array(references)
      telemetry = Array(telemetry)

      active = references.select do |reference|
        reference[:reference_status] == "Active"
      end

      valid = active.select do |reference|
        SOURCE_TYPES[reference[:source_record_type]] ==
          reference[:source_system] &&
          reference[:source_exists] &&
          !reference[:source_retired] &&
          !EXCLUDED_SOURCE_STATES.include?(
            reference[:source_status].to_s.downcase
          )
      end

      unresolved = active.reject do |reference|
        reference[:source_exists]
      end

      conflicting = active.reject do |reference|
        valid.include?(reference)
      end

      recent = valid.select do |reference|
        observed = reference[:observed_at]

        observed &&
          observed <= now &&
          observed >= now - MAXIMUM_EVIDENCE_AGE
      end

      current = telemetry.select do |entry|
        entry[:classification] == "Current"
      end

      stale = telemetry.any? do |entry|
        entry[:classification] == "Stale"
      end

      classification, confidence =
        if retired || lifecycle_status == "Retired"
          [ "Excluded - retired", "Not applicable" ]

        elsif lifecycle_status == "Active"
          [ "Existing active CI - preserve", "Existing governance" ]

        elsif lifecycle_status != "Unknown"
          [ "Explicit lifecycle review required", "Unassessed" ]

        elsif unresolved.any? || conflicting.any?
          [ "Source reconciliation required", "Low" ]

        elsif valid.empty?
          [ "Authoritative evidence missing", "Low" ]

        elsif current.any?
          [ "Current evidence - governance review", "High" ]

        elsif stale
          [ "Telemetry refresh required", "Historical" ]

        elsif recent.any?
          [ "Recent source evidence - technical review", "Moderate" ]

        else
          [ "Source-backed - technical verification required", "Historical" ]
        end

      {
        classification: classification,
        confidence: confidence,
        valid_reference_count: valid.size,
        unresolved_reference_count: unresolved.size,
        conflicting_reference_count: conflicting.size,
        recent_reference_count: recent.size,
        current_monitoring_count: current.size,
        governance_review_candidate:
          classification == "Current evidence - governance review",
        automatic_activation_authorised: false
      }
    end
  end
end
