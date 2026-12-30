require "minitest/autorun"
require "active_support/all"

require_relative "../../../app/services/cmdb/resource_evidence_gate"
require_relative "../../../app/services/cmdb/resource_assurance_policy"

class ResourceAssurancePolicyTest < Minitest::Test
  Policy = Cmdb::ResourceAssurancePolicy

  def evidence
    {
      provenance_verified: true,
      resource_identity_verified: true,
      collection_successful: true,
      resource_state_verified: true,
      conflicting_evidence: false,
      source_sha256: "a" * 64,
      observed_at: Time.current - 30.seconds
    }
  end

  def assess(
    identity: true,
    observations: [ { evidence: evidence } ],
    status: "Unknown"
  )
    Policy.assess(
      identity_complete: identity,
      observations: observations,
      lifecycle_status: status
    )
  end

  def test_positive_evidence_gate
    result = assess

    assert result[:evidence_gate_satisfied]
    assert_equal "EvidenceGateSatisfied", result[:classification]
    assert_empty result[:blockers]
  end

  def test_positive_gate_does_not_authorise_activation
    result = assess

    refute result[:eligible_for_activation_review]
    refute result[:eligible_for_dependency_review]
    refute result[:automatic_activation_authorised]
    refute result[:automatic_dependency_approval_authorised]
    assert result[:administrative_approval_required]
  end

  def test_missing_identity
    result = assess(identity: false)

    assert_equal "IdentityIncomplete", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_missing_observations
    result = assess(observations: [])

    assert_equal "EvidenceMissing", result[:classification]
    assert_includes result[:blockers], "TechnicalEvidenceMissing"
  end

  def test_historical_evidence
    result = assess(
      observations: [ {
        evidence: evidence.merge(
          observed_at: Time.current - 1.day
        )
      } ]
    )

    assert_equal "HistoricalEvidence", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_unverified_provenance
    result = assess(
      observations: [ {
        evidence: evidence.merge(provenance_verified: false)
      } ]
    )

    assert_equal "ProvenanceUnverified", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_conflicting_evidence
    result = assess(
      observations: [ {
        evidence: evidence.merge(conflicting_evidence: true)
      } ]
    )

    assert_equal "EvidenceConflict", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_future_timestamp
    result = assess(
      observations: [ {
        evidence: evidence.merge(
          observed_at: Time.current + 1.hour
        )
      } ]
    )

    assert_equal "InvalidEvidenceTimestamp", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_unsuccessful_collection
    result = assess(
      observations: [ {
        evidence: evidence.merge(collection_successful: false)
      } ]
    )

    assert_equal "TechnicalVerificationRequired", result[:classification]
    refute result[:evidence_gate_satisfied]
  end

  def test_retired_resource
    result = assess(status: "Retired")

    assert_includes result[:blockers], "LifecycleNotUnknown"
    refute result[:evidence_gate_satisfied]
  end

  def test_all_observations_must_pass
    result = assess(
      observations: [
        { evidence: evidence },
        {
          evidence: evidence.merge(
            resource_identity_verified: false
          )
        }
      ]
    )

    refute result[:evidence_gate_satisfied]
    assert_includes result[:blockers], "ResourceIdentityUnverified"
  end

  def test_missing_digest
    result = assess(
      observations: [ {
        evidence: evidence.merge(source_sha256: nil)
      } ]
    )

    assert_includes result[:blockers], "InvalidEvidenceDigest"
    refute result[:evidence_gate_satisfied]
  end
end
