module EnterpriseIntegration
  class AttentionPolicy
    VERSION = "1.0-advisory".freeze

    def self.coverage(domain:, label:, total:, covered:)
      unless total.is_a?(Integer) &&
             covered.is_a?(Integer) &&
             total >= 0 &&
             covered.between?(0, total)
        raise ArgumentError, "Invalid coverage population"
      end

      uncovered = total - covered

      {
        domain: domain,
        label: label,
        total: total,
        covered: covered,
        uncovered: uncovered,
        percentage: total.zero? ? nil :
          (covered * 100.0 / total).round(2),
        state: if total.zero?
          "NotAssessed"
               elsif uncovered.positive?
          "EvidenceGap"
               else
          "CoverageComplete"
               end,
        actual_service_disruption: "NotEstablished",
        read_only: true
      }
    end

    def self.review(domain:, title:, count:, rationale:)
      unless count.is_a?(Integer) && count >= 0
        raise ArgumentError, "Invalid attention population"
      end

      return nil if count.zero?

      {
        domain: domain,
        title: title,
        count: count,
        rationale: rationale,
        classification: "ManagementReview",
        operational_severity: "NotAssigned",
        automatic_remediation: false,
        read_only: true
      }
    end

    def self.population(count)
      unless count.is_a?(Integer) && count >= 0
        raise ArgumentError, "Invalid record population"
      end

      count.zero? ? "NoRegisteredRecords" : "RecordsAvailable"
    end
  end
end
