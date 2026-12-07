require "minitest/autorun"
require "time"
require_relative "../../../app/services/cmdb/resource_lifecycle_policy"

class ResourceLifecyclePolicyTest < Minitest::Test
  def setup
    @now = Time.utc(2026, 12, 7, 18, 30, 0)

    @evidence = {
      kind: "ServiceObservation",
      provenance_verified: true,
      resource_identity_verified: true,
      collection_successful: true,
      resource_state_verified: true,
      conflicting_evidence: false,
      source_sha256: "a" * 64,
      observed_at: @now - 60
    }
  end

  def assess(**overrides)
    arguments = {
      lifecycle_status: "Unknown",
      source_identity_verified: true,
      source_record_type: "InfrastructureServiceInstance",
      evidence: @evidence,
      now: @now,
      maximum_age_seconds: 900
    }.merge(overrides)

    Cmdb::ResourceLifecyclePolicy.assess(**arguments)
  end

  def assert_blocked(result, blocker)
    refute result[:technical_evidence_eligible]
    assert_includes result[:blockers], blocker
    refute result[:automatic_activation_authorised]
  end

  def test_positive_evidence_requires_approval
    result = assess

    assert result[:technical_evidence_eligible]
    assert_equal "Active", result[:proposed_status]
    assert result[:administrative_approval_required]
    refute result[:automatic_activation_authorised]
    refute result[:automatic_dependency_approval_authorised]
  end

  def test_missing_evidence
    assert_blocked(
      assess(evidence: nil),
      "TechnicalEvidenceMissing"
    )
  end

  def test_unverified_source
    assert_blocked(
      assess(source_identity_verified: false),
      "SourceIdentityUnverified"
    )
  end

  def test_unsupported_source_type
    assert_blocked(
      assess(source_record_type: "UnknownModel"),
      "UnsupportedResourceType"
    )
  end

  def test_retired_ci
    assert_blocked(
      assess(lifecycle_status: "Retired"),
      "LifecycleNotUnknown"
    )
  end

  def test_active_ci
    assert_blocked(
      assess(lifecycle_status: "Active"),
      "LifecycleNotUnknown"
    )
  end

  def test_wrong_evidence_kind
    assert_blocked(
      assess(evidence: @evidence.merge(kind: "TopologyObservation")),
      "EvidenceKindMismatch"
    )
  end

  def test_unverified_provenance
    assert_blocked(
      assess(evidence: @evidence.merge(provenance_verified: false)),
      "EvidenceProvenanceUnverified"
    )
  end

  def test_wrong_resource_identity
    assert_blocked(
      assess(evidence: @evidence.merge(resource_identity_verified: false)),
      "EvidenceResourceIdentityMismatch"
    )
  end

  def test_failed_collection
    assert_blocked(
      assess(evidence: @evidence.merge(collection_successful: false)),
      "EvidenceCollectionUnsuccessful"
    )
  end

  def test_unverified_resource_state
    assert_blocked(
      assess(evidence: @evidence.merge(resource_state_verified: false)),
      "EvidenceResourceStateUnverified"
    )
  end

  def test_conflicting_evidence
    assert_blocked(
      assess(evidence: @evidence.merge(conflicting_evidence: true)),
      "EvidenceConflict"
    )
  end

  def test_missing_conflict_assessment
    assert_blocked(
      assess(evidence: @evidence.reject { |key, _| key == :conflicting_evidence }),
      "EvidenceConflict"
    )
  end

  def test_invalid_digest
    assert_blocked(
      assess(evidence: @evidence.merge(source_sha256: "invalid")),
      "EvidenceDigestInvalid"
    )
  end

  def test_stale_evidence
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: @now - 901)),
      "EvidenceStale"
    )
  end

  def test_future_evidence
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: @now + 1)),
      "EvidenceFutureDated"
    )
  end

  def test_missing_timestamp
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: nil)),
      "EvidenceTimestampMissing"
    )
  end

  def test_invalid_freshness_policy
    assert_blocked(
      assess(maximum_age_seconds: 0),
      "InvalidFreshnessPolicy"
    )
  end

  def test_all_supported_source_types
    mapping = Cmdb::ResourceLifecyclePolicy::SUPPORTED_SOURCE_TYPES

    assert_equal 5, mapping.length

    mapping.each do |source_type, kind|
      result = assess(
        source_record_type: source_type,
        evidence: @evidence.merge(kind: kind)
      )

      assert result[:technical_evidence_eligible]
      refute result[:automatic_activation_authorised]
    end
  end
end
