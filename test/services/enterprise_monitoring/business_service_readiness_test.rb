# frozen_string_literal: true

require "minitest/autorun"

require_relative "../../../app/services/enterprise_monitoring/business_service_readiness"

class BusinessServiceReadinessTest < Minitest::Test
  def assess(**overrides)
    EnterpriseMonitoring::BusinessServiceReadiness.assess(
      **{
        status: "Planned",
        criticality: "High",
        dependency_count: 2,
        active_dependency_count: 2,
        invalid_dependency_count: 0,
        monitored_dependency_count: 1,
        business_owner: "Synthetic business owner",
        technical_owner: "Synthetic technical owner",
        support_group: "Synthetic support group",
        recovery_time_minutes: 60,
        recovery_point_minutes: 15
      }.merge(overrides)
    )
  end

  def test_ready_for_governance_review
    assert_equal "Ready for governance review",
                 assess[:classification]
  end

  def test_activation_never_authorised
    refute assess[:activation_authorised]
  end

  def test_unknown_criticality
    refute assess(criticality: "Unknown")[:baseline_checks_passed]
  end

  def test_missing_dependencies
    refute assess(
      dependency_count: 0,
      active_dependency_count: 0
    )[:baseline_checks_passed]
  end

  def test_inactive_dependencies
    refute assess(
      active_dependency_count: 0
    )[:baseline_checks_passed]
  end

  def test_invalid_dependencies
    refute assess(
      invalid_dependency_count: 1
    )[:baseline_checks_passed]
  end

  def test_active_service_with_gaps
    assert_equal "Active - governance gaps identified",
                 assess(
                   status: "Active",
                   criticality: "Unknown"
                 )[:classification]
  end

  def test_active_service_with_baseline_checks_passed
    assert_equal "Active - baseline checks passed",
                 assess(status: "Active")[:classification]
  end

  def test_retired_service_not_ready_for_activation
    assert_equal "Lifecycle review required",
                 assess(status: "Retired")[:classification]
  end

  def test_monitoring_gap_disclosed
    assert_includes assess(
      monitored_dependency_count: 0
    )[:observations],
      "No Microsoft monitoring linkage established"
  end

  def test_non_active_dependencies_disclosed
    assert_includes assess(
      active_dependency_count: 1
    )[:observations],
      "Non-active dependencies require lifecycle review"
  end

  def test_direct_and_indirect_linkage
    traversal = {
      nodes: [ {
        configuration_item_id: 20,
        depth: 1,
        relationship_path: [ 100 ]
      } ]
    }

    dependencies = {
      10 => [ {
        dependency_id: 1,
        business_service_id: 99,
        dependency_status: "Inactive"
      } ],
      20 => [ {
        dependency_id: 2,
        business_service_id: 99,
        dependency_status: "Active"
      } ]
    }

    links = EnterpriseMonitoring::BusinessServiceReadiness
      .link_dependencies(
        root_id: 10,
        traversal: traversal,
        dependencies: dependencies
      )

    assert_equal 2, links.size
    assert_equal [ "Direct", "Indirect" ], links.map { |r| r[:linkage] }
    assert_equal [ "Inactive", "Active" ], links.map { |r| r[:dependency_status] }
    assert_equal [ 100 ], links.last[:relationship_path]
  end

  def test_unconnected_service
    links = EnterpriseMonitoring::BusinessServiceReadiness
      .link_dependencies(
        root_id: 10,
        traversal: { nodes: [] },
        dependencies: {}
      )

    assert_empty links
  end

  def test_missing_business_owner
    refute assess(business_owner: nil)[:baseline_checks_passed]
  end

  def test_missing_technical_owner
    refute assess(technical_owner: "")[:baseline_checks_passed]
  end

  def test_missing_support_group
    refute assess(support_group: " ")[:baseline_checks_passed]
  end

  def test_missing_recovery_time_objective
    refute assess(recovery_time_minutes: nil)[:baseline_checks_passed]
  end

  def test_missing_recovery_point_objective
    refute assess(recovery_point_minutes: nil)[:baseline_checks_passed]
  end

  def test_negative_recovery_objective
    refute assess(recovery_time_minutes: -1)[:baseline_checks_passed]
  end

  def test_zero_recovery_objective
    assert assess(
      recovery_time_minutes: 0,
      recovery_point_minutes: 0
    )[:baseline_checks_passed]
  end

  def test_unsupported_criticality
    refute assess(criticality: "Unclassified")[:baseline_checks_passed]
  end

  def test_unsupported_draft_lifecycle
    assert_equal "Lifecycle review required",
                 assess(status: "Draft")[:classification]
  end

  def test_inactive_service_requires_lifecycle_review
    assert_equal "Lifecycle review required",
                 assess(status: "Inactive")[:classification]
  end
end
