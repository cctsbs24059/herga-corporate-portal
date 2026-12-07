require "time"

module Cmdb
  class ResourceEvidenceGate
    VERSION = "1.0".freeze

    def self.assess(
      evidence:,
      now: Time.current,
      maximum_age_seconds: 900
    )
      blockers = []

      evidence = {} unless evidence.is_a?(Hash)

      blockers << "InvalidFreshnessPolicy" unless
        maximum_age_seconds.is_a?(Integer) &&
        maximum_age_seconds.positive?

      {
        provenance_verified: "EvidenceProvenanceUnverified",
        resource_identity_verified: "ResourceIdentityUnverified",
        collection_successful: "CollectionUnsuccessful",
        resource_state_verified: "ResourceStateUnverified"
      }.each do |field, blocker|
        blockers << blocker unless evidence[field] == true
      end

      blockers << "ConflictingEvidence" unless
        evidence[:conflicting_evidence] == false

      blockers << "InvalidEvidenceDigest" unless
        evidence[:source_sha256].is_a?(String) &&
        evidence[:source_sha256].match?(/\A[0-9a-f]{64}\z/)

      observed_at = evidence[:observed_at]

      if observed_at.is_a?(String)
        begin
          observed_at = Time.iso8601(observed_at)
        rescue ArgumentError
          observed_at = nil
        end
      end

      if !observed_at.respond_to?(:to_time)
        blockers << "EvidenceTimestampMissing"
      elsif observed_at.to_time > now.to_time
        blockers << "FutureDatedEvidence"
      elsif maximum_age_seconds.is_a?(Integer) &&
            now.to_time - observed_at.to_time >
              maximum_age_seconds
        blockers << "EvidenceStale"
      end

      {
        policy_version: VERSION,
        eligible_for_administrative_review: blockers.empty?,
        blockers: blockers.uniq,
        administrative_approval_required: true,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end
  end
end
