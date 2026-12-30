require "test_helper"

module EnterpriseIntegration
  class IncidentPolicyTest < ActiveSupport::TestCase
    def assess(**options)
      IncidentPolicy.call(**{
        source_kind: "OperationalEvent",
        severity: "Critical",
        configuration_item_id: 1
      }.merge(options))
    end

    test "governance actions cannot propose incidents" do
      result = assess(source_kind: "MonitoringGovernance")

      assert_equal "NotEligible", result[:decision]
    end

    test "critical operational evidence requires proposal review" do
      assert_equal "IncidentProposalReview",
        assess[:decision]
    end

    test "missing identity requires review" do
      assert_equal "IdentityReview",
        assess(configuration_item_id: nil)[:decision]
    end

    test "informational evidence is not eligible" do
      assert_equal "NotEligible",
        assess(severity: "Info")[:decision]
    end

    test "unknown severity cannot propose an incident" do
      assert_equal "ReviewRequired",
        assess(severity: nil)[:decision]
    end

    test "warning severity requires review" do
      assert_equal "ReviewRequired",
        assess(severity: "Warning")[:decision]
    end

    test "recovery requires existing incident review" do
      assert_equal "RecoveryReview",
        assess(state: "Recovered")[:decision]
    end

    test "related tickets require correlation review" do
      result = assess(candidate_ticket_ids: [ 4, 7 ])

      assert_equal "CorrelationReview", result[:decision]
      assert_equal [ 4, 7 ], result[:candidate_ticket_ids]
    end

    test "existing escalation prevents unreviewed proposal" do
      result = assess(existing_escalation_ticket_ids: [ 4 ])

      assert_equal "CorrelationReview", result[:decision]
    end

    test "candidate ticket identifiers are deduplicated" do
      result = assess(
        candidate_ticket_ids: [ 4, 7 ],
        existing_escalation_ticket_ids: [ 4, 9 ]
      )

      assert_equal [ 4, 7, 9 ],
        result[:candidate_ticket_ids]
    end

    test "unknown source kind requires review" do
      assert_equal "ReviewRequired",
        assess(source_kind: "Unknown")[:decision]
    end

    test "preview never grants mutation authority" do
      result = assess

      assert_equal false,
        result[:automatic_creation_authorised]

      assert_equal false,
        result[:automatic_correlation_authorised]

      assert_equal false,
        result[:operational_mutation_authorised]

      assert_equal true, result[:read_only]
    end
  end
end
