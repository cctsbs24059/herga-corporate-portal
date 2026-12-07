module Cmdb
  class ResourceAssurancePolicy
    VERSION = "1.0".freeze

    def self.assess(
      identity_complete:,
      observations:,
      lifecycle_status:,
      now: Time.current
    )
      blockers = []

      blockers << "IdentityContractIncomplete" unless
        identity_complete == true

      blockers << "LifecycleNotUnknown" unless
        lifecycle_status == "Unknown"

      observations = Array(observations)

      blockers << "TechnicalEvidenceMissing" if
        observations.empty?

      assessments = observations.map do |observation|
        evidence = observation[:evidence]

        result = ResourceEvidenceGate.assess(
          evidence: evidence,
          now: now
        )

        blockers.concat(result.fetch(:blockers))

        {
          reference_id: observation[:reference_id],
          source_record_type:
            observation[:source_record_type],
          evidence: evidence,
          gate: result
        }
      end

      blockers = blockers.uniq.sort

      classification =
        if identity_complete != true
          "IdentityIncomplete"
        elsif observations.empty?
          "EvidenceMissing"
        elsif blockers.include?("ConflictingEvidence")
          "EvidenceConflict"
        elsif blockers.include?("FutureDatedEvidence")
          "InvalidEvidenceTimestamp"
        elsif blockers.include?("EvidenceStale")
          "HistoricalEvidence"
        elsif blockers.include?("EvidenceProvenanceUnverified")
          "ProvenanceUnverified"
        elsif blockers.any?
          "TechnicalVerificationRequired"
        else
          "EvidenceGateSatisfied"
        end

      {
        policy_version: VERSION,
        classification: classification,
        blockers: blockers,
        observations: assessments,
        identity_contract_complete:
          identity_complete == true,
        evidence_gate_satisfied: blockers.empty?,
        eligible_for_activation_review: false,
        eligible_for_dependency_review: false,
        administrative_approval_required: true,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end
  end
end
