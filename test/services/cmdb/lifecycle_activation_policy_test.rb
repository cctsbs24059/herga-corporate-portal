require "minitest/autorun"
require_relative "../../../app/services/cmdb/lifecycle_activation_policy"

class LifecycleActivationPolicyTest < Minitest::Test
  def assess(**overrides)
    Cmdb::LifecycleActivationPolicy.assess(
      **{
        lifecycle_status: "Unknown",
        retired: false,
        identity_verified: true,
        authoritative_asset: true,
        current_evidence: true,
        conflicting_evidence: false
      }.merge(overrides)
    )
  end

  def test_positive_eligibility
    result = assess
    assert result[:eligible]
    assert_equal "Active", result[:proposed_status]
    refute result[:automatic_activation_authorised]
  end

  def test_existing_active_ci
    refute assess(lifecycle_status: "Active")[:eligible]
  end

  def test_retired_ci
    refute assess(retired: true)[:eligible]
  end

  def test_unverified_identity
    refute assess(identity_verified: false)[:eligible]
  end

  def test_unverified_asset
    refute assess(authoritative_asset: false)[:eligible]
  end

  def test_stale_evidence
    refute assess(current_evidence: false)[:eligible]
  end

  def test_conflicting_evidence
    refute assess(conflicting_evidence: true)[:eligible]
  end

  def test_multiple_blockers
    result = assess(
      identity_verified: false,
      current_evidence: false
    )

    assert_equal 2, result[:blockers].size
    assert_nil result[:proposed_status]
  end

  def test_inactive_ci
    refute assess(lifecycle_status: "Inactive")[:eligible]
  end

  def test_planned_ci
    refute assess(lifecycle_status: "Planned")[:eligible]
  end
end
