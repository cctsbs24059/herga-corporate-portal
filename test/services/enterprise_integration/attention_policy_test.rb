require "test_helper"

module EnterpriseIntegration
  class AttentionPolicyTest < ActiveSupport::TestCase
    test "complete coverage is not an availability determination" do
      result = AttentionPolicy.coverage(
        domain: "CMDB", label: "Coverage", total: 10, covered: 10
      )

      assert_equal "CoverageComplete", result[:state]
      assert_equal 100.0, result[:percentage]
      assert_equal "NotEstablished", result[:actual_service_disruption]
    end

    test "incomplete coverage reports evidence gap" do
      result = AttentionPolicy.coverage(
        domain: "CMDB", label: "Coverage", total: 10, covered: 7
      )

      assert_equal "EvidenceGap", result[:state]
      assert_equal 3, result[:uncovered]
      assert_equal 70.0, result[:percentage]
    end

    test "empty population remains not assessed" do
      result = AttentionPolicy.coverage(
        domain: "ITSM", label: "Coverage", total: 0, covered: 0
      )

      assert_equal "NotAssessed", result[:state]
      assert_nil result[:percentage]
    end

    test "invalid coverage is rejected" do
      assert_raises(ArgumentError) do
        AttentionPolicy.coverage(
          domain: "CMDB", label: "Coverage", total: 5, covered: 6
        )
      end
    end

    test "negative populations are rejected" do
      assert_raises(ArgumentError) do
        AttentionPolicy.population(-1)
      end
    end

    test "empty population does not establish health" do
      assert_equal "NoRegisteredRecords", AttentionPolicy.population(0)
    end

    test "positive population is classified as available records" do
      assert_equal "RecordsAvailable", AttentionPolicy.population(3)
    end

    test "zero review population does not create attention entry" do
      assert_nil AttentionPolicy.review(
        domain: "CMDB", title: "Review", count: 0, rationale: "Review"
      )
    end

    test "management review does not assign severity or remediation" do
      result = AttentionPolicy.review(
        domain: "CMDB", title: "Review", count: 3, rationale: "Review"
      )

      assert_equal "ManagementReview", result[:classification]
      assert_equal "NotAssigned", result[:operational_severity]
      refute result[:automatic_remediation]
    end
  end
end
