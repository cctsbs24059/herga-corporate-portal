require "time"
require "json"
require "digest"

module Cmdb
  class AuthenticatedResourceLifecyclePolicy
    VERSION = "1.0".freeze

    DEFAULT_MAXIMUM_AGE_SECONDS = 900

    def self.assess(
      lifecycle_status:,
      evidence:,
      scope_active:,
      source_identity_verified:,
      now: Time.current,
      maximum_age_seconds: DEFAULT_MAXIMUM_AGE_SECONDS
    )
      blockers = []

      evidence = {} unless evidence.is_a?(Hash)

      unless lifecycle_status == "Unknown" ||
             lifecycle_status == "Planned" ||
             lifecycle_status == "Inactive"
        blockers << "LifecycleStatusNotEligible"
      end

      blockers << "InactiveResourceScope" unless
        scope_active == true

      blockers << "SourceIdentityNotVerified" unless
        source_identity_verified == true

      {
        authenticated_evidence: "EvidenceNotAuthenticated",
        provenance_verified: "EvidenceProvenanceNotVerified",
        resource_identity_verified: "ResourceIdentityNotVerified",
        collection_successful: "CollectionNotSuccessful",
        resource_state_verified: "PositiveResourceStateNotVerified"
      }.each do |field, blocker|
        blockers << blocker unless evidence[field] == true
      end

      blockers << "ConflictingOrUnresolvedEvidence" unless
        evidence[:conflicting_evidence] == false

      digest = evidence[:source_sha256]

      unless digest.is_a?(String) &&
             digest.match?(/\A[0-9a-f]{64}\z/)
        blockers << "InvalidEvidenceDigest"
      end

      valid_age_policy =
        maximum_age_seconds.is_a?(Integer) &&
        maximum_age_seconds.positive?

      blockers << "InvalidFreshnessPolicy" unless
        valid_age_policy

      observed_at = parse_time(evidence[:observed_at])

      if observed_at.nil?
        blockers << "InvalidObservationTimestamp"
      elsif observed_at > now
        blockers << "FutureDatedEvidence"
      elsif valid_age_policy &&
            (now - observed_at) > maximum_age_seconds
        blockers << "StaleEvidence"
      end

      eligible = blockers.empty?

      {
        policy_version: VERSION,
        lifecycle_status: lifecycle_status,
        technical_evidence_eligible: eligible,
        eligible_for_administrative_review: eligible,
        proposed_status: eligible ? "Active" : nil,
        blockers: blockers,
        administrative_approval_required: true,
        operational_health_verified: false,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end

    def self.parse_time(value)
      return Time.iso8601(value) if value.is_a?(String)
      return value.to_time if value.respond_to?(:to_time)

      nil
    rescue ArgumentError, TypeError
      nil
    end

    private_class_method :parse_time
  end
end
