# frozen_string_literal: true

module EnterpriseIntegration
  class ExecutiveIndicatorPolicy
    VERSION = "1.0-advisory"

    def self.coverage(domain:, label:, total:, covered:)
      unless total.is_a?(Integer) &&
             covered.is_a?(Integer) &&
             total >= 0 &&
             covered.between?(0, total)
        raise ArgumentError, "Invalid executive indicator population"
      end

      percentage = total.zero? ? nil :
        (covered.to_f * 100 / total).round(2)

      state = if total.zero?
        "NotAssessed"
      elsif covered == total
        "CoverageComplete"
      else
        "EvidenceGap"
      end

      {
        domain: domain,
        label: label,
        total: total,
        covered: covered,
        uncovered: total - covered,
        percentage: percentage,
        state: state,
        measurement_scope: "RegisteredEvidence",
        operational_health_established: false,
        compliance_certified: false,
        read_only: true
      }
    end

    def self.population(count)
      unless count.is_a?(Integer) && count >= 0
        raise ArgumentError, "Invalid executive population"
      end

      {
        count: count,
        state: count.zero? ?
          "NoRegisteredRecords" : "RecordsAvailable",
        operational_health_established: false,
        read_only: true
      }
    end
  end
end
