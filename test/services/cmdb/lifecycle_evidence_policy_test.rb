require "minitest/autorun"
require_relative "../../../app/services/cmdb/lifecycle_evidence_policy"

class LifecycleEvidencePolicyTest < Minitest::Test
  NOW = Time.utc(2026, 12, 7, 12, 0, 0)

  def reference(**overrides)
    {
      source_record_type: "InfrastructureAsset",
      source_system: "Infrastructure",
      reference_status: "Active",
      source_exists: true,
      source_retired: false,
      source_status: "Active",
      observed_at: NOW - 60
    }.merge(overrides)
  end

  def assess(**overrides)
    Cmdb::LifecycleEvidencePolicy.assess(
      **{
        lifecycle_status: "Unknown",
        retired: false,
        references: [ reference ],
        telemetry: [],
        now: NOW
      }.merge(overrides)
    )
  end

  def test_recent_source_requires_technical_review
    assert_equal "Moderate", assess[:confidence]
  end

  def test_current_telemetry_supports_governance_review
    result = assess(
      telemetry: [ { classification: "Current" } ]
    )

    assert result[:governance_review_candidate]
    refute result[:automatic_activation_authorised]
  end

  def test_stale_telemetry_requires_refresh
    assert_equal(
      "Telemetry refresh required",
      assess(telemetry: [ { classification: "Stale" } ])[:classification]
    )
  end

  def test_missing_source
    assert_equal(
      "Source reconciliation required",
      assess(references: [ reference(source_exists: false) ])[:classification]
    )
  end

  def test_source_system_mismatch
    assert_equal(
      "Source reconciliation required",
      assess(references: [ reference(source_system: "Other") ])[:classification]
    )
  end

  def test_retired_source
    assert_equal(
      "Source reconciliation required",
      assess(references: [ reference(source_retired: true) ])[:classification]
    )
  end

  def test_inactive_source
    assert_equal(
      "Source reconciliation required",
      assess(references: [ reference(source_status: "Inactive") ])[:classification]
    )
  end

  def test_retired_ci_excluded
    assert_equal(
      "Excluded - retired",
      assess(retired: true)[:classification]
    )
  end

  def test_active_ci_preserved
    assert_equal(
      "Existing active CI - preserve",
      assess(lifecycle_status: "Active")[:classification]
    )
  end

  def test_no_source_evidence
    assert_equal(
      "Authoritative evidence missing",
      assess(references: [])[:classification]
    )
  end

  def test_future_source_timestamp_not_recent
    assert_equal(
      0,
      assess(references: [ reference(observed_at: NOW + 60) ])[:recent_reference_count]
    )
  end

  def test_old_source_timestamp_not_recent
    assert_equal(
      0,
      assess(references: [ reference(observed_at: NOW - 172800) ])[:recent_reference_count]
    )
  end

  def test_missing_timestamp_not_recent
    assert_equal(
      0,
      assess(references: [ reference(observed_at: nil) ])[:recent_reference_count]
    )
  end

  def test_conflicting_source_blocks_current_telemetry
    result = assess(
      references: [ reference(source_retired: true) ],
      telemetry: [ { classification: "Current" } ]
    )

    refute result[:governance_review_candidate]
  end

  def test_inactive_reference_not_valid
    assert_equal(
      0,
      assess(references: [ reference(reference_status: "Inactive") ])[:valid_reference_count]
    )
  end

  def test_no_automatic_activation
    %w[Unknown Active Inactive Retired].each do |status|
      refute assess(lifecycle_status: status)[:automatic_activation_authorised]
    end
  end
end
