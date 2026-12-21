module EnterpriseIntegration
  class GrcEvidencePolicy
    VERSION = "1.0-advisory".freeze

    def self.coverage(label:, total:, covered:)
      unless total.is_a?(Integer) &&
             covered.is_a?(Integer) &&
             total >= 0 &&
             covered.between?(0, total)
        raise ArgumentError, "Invalid GRC evidence population"
      end

      {
        label: label,
        total: total,
        covered: covered,
        uncovered: total - covered,
        percentage: total.zero? ? nil :
          (covered * 100.0 / total).round(2),
        state: if total.zero?
          "NotAssessed"
               elsif covered == total
          "EvidencePresent"
               else
          "EvidenceGap"
               end,
        effectiveness_established: false,
        compliance_certified: false,
        read_only: true
      }
    end

    def self.review(label:, count:, rationale:)
      unless count.is_a?(Integer) && count >= 0
        raise ArgumentError, "Invalid GRC review population"
      end

      return nil if count.zero?

      {
        domain: "Governance Risk and Compliance",
        title: label,
        count: count,
        rationale: rationale,
        classification: "GovernanceReview",
        operational_severity: "NotAssigned",
        automatic_remediation: false,
        automatic_risk_acceptance: false,
        read_only: true
      }
    end

    def self.assurance_state(tests:, reviews:)
      unless tests.is_a?(Integer) &&
             reviews.is_a?(Integer) &&
             tests >= 0 &&
             reviews.between?(0, tests)
        raise ArgumentError, "Invalid assurance population"
      end

      return "NoRegisteredTests" if tests.zero?
      return "IndependentReviewGap" if reviews < tests

      "ReviewEvidencePresent"
    end
  end
end
