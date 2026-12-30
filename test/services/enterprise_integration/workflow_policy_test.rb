require "test_helper"

module EnterpriseIntegration
  class WorkflowPolicyTest < ActiveSupport::TestCase
    test "single incident does not meet recurrence threshold" do
      refute WorkflowPolicy.problem_candidate?(incident_count: 1)
    end

    test "two incidents meet advisory recurrence threshold" do
      assert WorkflowPolicy.problem_candidate?(incident_count: 2)
    end

    test "missing recovery prevents closure readiness" do
      result = WorkflowPolicy.closure_review(
        configuration_item_count: 1,
        linked_change_count: 0
      )
      assert_equal "EvidenceRequired", result[:decision]
      refute result[:automatic_closure_authorised]
    end

    test "missing configuration item remains an evidence gap" do
      result = WorkflowPolicy.closure_review(
        configuration_item_count: 0,
        linked_change_count: 0,
        recovery_verified: true
      )
      assert_equal "EvidenceRequired", result[:decision]
      assert_equal 1, result[:gaps].size
    end

    test "registered change requires independent outcome review" do
      result = WorkflowPolicy.closure_review(
        configuration_item_count: 1,
        linked_change_count: 1,
        recovery_verified: true
      )
      assert_equal "EvidenceRequired", result[:decision]
    end

    test "positive evidence permits manual review only" do
      result = WorkflowPolicy.closure_review(
        configuration_item_count: 1,
        linked_change_count: 0,
        recovery_verified: true
      )
      assert_equal "ManualClosureReview", result[:decision]
      refute result[:automatic_closure_authorised]
      refute result[:automatic_priority_assignment]
    end

    test "missing change evidence is explicitly reported" do
      result = WorkflowPolicy.change_review(
        risk_level: nil,
        plan_present: false,
        implementation_count: 0
      )
      assert_equal "NotAssessed", result[:risk_level]
      assert_equal 3, result[:evidence_gaps].size
    end

    test "registered implementation does not prove remediation" do
      result = WorkflowPolicy.change_review(
        risk_level: "High",
        plan_present: true,
        implementation_count: 1
      )
      assert_empty result[:evidence_gaps]
      refute result[:approval_inferred]
      refute result[:successful_remediation_inferred]
    end
  end
end
