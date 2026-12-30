module Cmdb
  class ResourceLifecyclePolicy
    VERSION = "1.0".freeze

    SUPPORTED_SOURCE_TYPES = {
      "DirectoryForest" => "DirectoryDiscovery",
      "DirectoryDomain" => "DirectoryDiscovery",
      "InfrastructureServiceInstance" => "ServiceObservation",
      "InfrastructureTopologyResource" => "TopologyObservation",
      "InfrastructureConfigurationResource" => "ConfigurationObservation"
    }.freeze

    def self.assess(
      lifecycle_status:,
      source_identity_verified:,
      source_record_type:,
      evidence: nil,
      now: Time.current,
      maximum_age_seconds: 900
    )
      blockers = []

      required_kind = SUPPORTED_SOURCE_TYPES[source_record_type]

      blockers << "UnsupportedResourceType" unless required_kind

      blockers << "SourceIdentityUnverified" unless
        source_identity_verified == true

      blockers << "LifecycleNotUnknown" unless
        lifecycle_status == "Unknown"

      valid_age = maximum_age_seconds.is_a?(Integer) &&
        maximum_age_seconds.positive?

      blockers << "InvalidFreshnessPolicy" unless valid_age

      unless evidence.is_a?(Hash)
        blockers << "TechnicalEvidenceMissing"

        return result(
          required_kind,
          blockers,
          lifecycle_status
        )
      end

      blockers << "EvidenceKindMismatch" unless
        evidence[:kind] == required_kind

      blockers << "EvidenceProvenanceUnverified" unless
        evidence[:provenance_verified] == true

      blockers << "EvidenceResourceIdentityMismatch" unless
        evidence[:resource_identity_verified] == true

      blockers << "EvidenceCollectionUnsuccessful" unless
        evidence[:collection_successful] == true

      blockers << "EvidenceResourceStateUnverified" unless
        evidence[:resource_state_verified] == true

      blockers << "EvidenceConflict" unless
        evidence[:conflicting_evidence] == false

      digest = evidence[:source_sha256]

      blockers << "EvidenceDigestInvalid" unless
        digest.is_a?(String) &&
        digest.match?(/\A[0-9a-f]{64}\z/)

      observed_at = evidence[:observed_at]

      if !observed_at.respond_to?(:to_time)
        blockers << "EvidenceTimestampMissing"
      elsif valid_age
        age = now.to_time - observed_at.to_time

        blockers << "EvidenceFutureDated" if age.negative?

        blockers << "EvidenceStale" if
          age > maximum_age_seconds
      end

      result(required_kind, blockers, lifecycle_status)
    end

    def self.result(required_kind, blockers, lifecycle_status)
      {
        policy_version: VERSION,
        required_evidence_kind: required_kind,
        lifecycle_status: lifecycle_status,
        technical_evidence_eligible: blockers.empty?,
        blockers: blockers.uniq,
        proposed_status: blockers.empty? ? "Active" : nil,
        administrative_approval_required: true,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end

    private_class_method :result
  end
end
