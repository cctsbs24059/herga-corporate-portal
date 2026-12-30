require "minitest/autorun"
require "time"

require_relative "../../../app/services/cmdb/authenticated_resource_lifecycle_policy"

class AuthenticatedResourceLifecyclePolicyTest < Minitest::Test
  def setup
    @now = Time.utc(2026, 12, 7, 20, 0, 0)

    @evidence = {
      authenticated_evidence: true,
      provenance_verified: true,
      resource_identity_verified: true,
      collection_successful: true,
      resource_state_verified: true,
      conflicting_evidence: false,
      source_sha256: "a" * 64,
      observed_at: @now - 30
    }
  end

  def assess(**overrides)
    arguments = {
      lifecycle_status: "Unknown",
      evidence: @evidence,
      scope_active: true,
      source_identity_verified: true,
      now: @now,
      maximum_age_seconds: 900
    }.merge(overrides)

    Cmdb::AuthenticatedResourceLifecyclePolicy.assess(
      **arguments
    )
  end

  def assert_blocked(result, blocker)
    refute result.fetch(:technical_evidence_eligible)
    refute result.fetch(:eligible_for_administrative_review)
    assert_includes result.fetch(:blockers), blocker
    assert_nil result.fetch(:proposed_status)
    refute result.fetch(:automatic_activation_authorised)
    refute result.fetch(:automatic_dependency_approval_authorised)
  end

  def test_positive_evidence_allows_review_only
    result = assess

    assert result.fetch(:technical_evidence_eligible)
    assert result.fetch(:eligible_for_administrative_review)
    assert_equal "Active", result.fetch(:proposed_status)
    assert result.fetch(:administrative_approval_required)
    refute result.fetch(:automatic_activation_authorised)
    refute result.fetch(:automatic_dependency_approval_authorised)
    refute result.fetch(:operational_health_verified)
  end

  def test_retired_resource_is_blocked
    assert_blocked(
      assess(lifecycle_status: "Retired"),
      "LifecycleStatusNotEligible"
    )
  end

  def test_active_resource_is_not_reactivated
    assert_blocked(
      assess(lifecycle_status: "Active"),
      "LifecycleStatusNotEligible"
    )
  end

  def test_inactive_scope_is_blocked
    assert_blocked(
      assess(scope_active: false),
      "InactiveResourceScope"
    )
  end

  def test_unverified_source_is_blocked
    assert_blocked(
      assess(source_identity_verified: false),
      "SourceIdentityNotVerified"
    )
  end

  {
    authenticated_evidence: "EvidenceNotAuthenticated",
    provenance_verified: "EvidenceProvenanceNotVerified",
    resource_identity_verified: "ResourceIdentityNotVerified",
    collection_successful: "CollectionNotSuccessful",
    resource_state_verified: "PositiveResourceStateNotVerified"
  }.each do |field, blocker|
    define_method("test_missing_#{field}_is_blocked") do
      assert_blocked(
        assess(evidence: @evidence.merge(field => nil)),
        blocker
      )
    end

    define_method("test_false_#{field}_is_blocked") do
      assert_blocked(
        assess(evidence: @evidence.merge(field => false)),
        blocker
      )
    end
  end

  def test_conflicting_evidence_is_blocked
    assert_blocked(
      assess(
        evidence: @evidence.merge(conflicting_evidence: true)
      ),
      "ConflictingOrUnresolvedEvidence"
    )
  end

  def test_unknown_conflict_status_is_blocked
    assert_blocked(
      assess(
        evidence: @evidence.merge(conflicting_evidence: nil)
      ),
      "ConflictingOrUnresolvedEvidence"
    )
  end

  def test_invalid_digest_is_blocked
    assert_blocked(
      assess(evidence: @evidence.merge(source_sha256: "invalid")),
      "InvalidEvidenceDigest"
    )
  end

  def test_future_observation_is_blocked
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: @now + 1)),
      "FutureDatedEvidence"
    )
  end

  def test_stale_observation_is_blocked
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: @now - 901)),
      "StaleEvidence"
    )
  end

  def test_freshness_boundary_is_accepted
    result = assess(
      evidence: @evidence.merge(observed_at: @now - 900)
    )

    assert result.fetch(:eligible_for_administrative_review)
  end

  def test_invalid_timestamp_is_blocked
    assert_blocked(
      assess(evidence: @evidence.merge(observed_at: "invalid")),
      "InvalidObservationTimestamp"
    )
  end

  def test_invalid_freshness_policy_is_blocked
    assert_blocked(
      assess(maximum_age_seconds: 0),
      "InvalidFreshnessPolicy"
    )
  end

  def test_missing_evidence_is_blocked
    assert_blocked(
      assess(evidence: nil),
      "EvidenceNotAuthenticated"
    )
  end

  def test_string_true_is_not_accepted
    assert_blocked(
      assess(
        evidence: @evidence.merge(authenticated_evidence: "true")
      ),
      "EvidenceNotAuthenticated"
    )
  end
end
