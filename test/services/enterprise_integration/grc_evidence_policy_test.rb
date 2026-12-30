require "test_helper"

module EnterpriseIntegration
  class GrcEvidencePolicyTest < ActiveSupport::TestCase
    test "complete evidence does not certify compliance" do
      result = GrcEvidencePolicy.coverage(
        label: "Controls", total: 10, covered: 10
      )

      assert_equal "EvidencePresent", result[:state]
      assert_equal 100.0, result[:percentage]
      refute result[:effectiveness_established]
      refute result[:compliance_certified]
    end

    test "incomplete evidence is reported accurately" do
      result = GrcEvidencePolicy.coverage(
        label: "Controls", total: 10, covered: 6
      )

      assert_equal "EvidenceGap", result[:state]
      assert_equal 4, result[:uncovered]
      assert_equal 60.0, result[:percentage]
    end

    test "empty populations remain unassessed" do
      result = GrcEvidencePolicy.coverage(
        label: "Risks", total: 0, covered: 0
      )

      assert_equal "NotAssessed", result[:state]
      assert_nil result[:percentage]
    end

    test "invalid coverage is rejected" do
      assert_raises(ArgumentError) do
        GrcEvidencePolicy.coverage(
          label: "Risks", total: 5, covered: 6
        )
      end
    end

    test "negative populations are rejected" do
      assert_raises(ArgumentError) do
        GrcEvidencePolicy.coverage(
          label: "Risks", total: -1, covered: 0
        )
      end
    end

    test "zero review population produces no entry" do
      assert_nil GrcEvidencePolicy.review(
        label: "Review", count: 0, rationale: "Review"
      )
    end

    test "governance review cannot accept risk" do
      result = GrcEvidencePolicy.review(
        label: "Review", count: 3, rationale: "Review"
      )

      assert_equal "GovernanceReview", result[:classification]
      assert_equal "NotAssigned", result[:operational_severity]
      refute result[:automatic_risk_acceptance]
      refute result[:automatic_remediation]
    end

    test "empty assurance population is not certified" do
      assert_equal "NoRegisteredTests",
        GrcEvidencePolicy.assurance_state(tests: 0, reviews: 0)
    end

    test "missing reviews are identified" do
      assert_equal "IndependentReviewGap",
        GrcEvidencePolicy.assurance_state(tests: 10, reviews: 7)
    end

    test "complete review population establishes evidence only" do
      assert_equal "ReviewEvidencePresent",
        GrcEvidencePolicy.assurance_state(tests: 10, reviews: 10)
    end

    test "invalid assurance population is rejected" do
      assert_raises(ArgumentError) do
        GrcEvidencePolicy.assurance_state(tests: 2, reviews: 3)
      end
    end
  end
end
