module EnterpriseIntegration
  class WorkflowPolicy
    VERSION = "1.0-advisory".freeze
    RECURRENCE_THRESHOLD = 2
    RECURRENCE_DAYS = 90

    def self.problem_candidate?(incident_count:)
      incident_count.to_i >= RECURRENCE_THRESHOLD
    end

    def self.closure_review(
      configuration_item_count:,
      linked_change_count:,
      recovery_verified: false
    )
      gaps = []

      if configuration_item_count.to_i.zero?
        gaps << "No registered configuration item relationship"
      end

      unless recovery_verified == true
        gaps << "Incident-specific recovery has not been verified"
      end

      if linked_change_count.to_i.positive?
        gaps << "Linked change outcomes require independent review"
      end

      {
        decision: gaps.empty? ? "ManualClosureReview" : "EvidenceRequired",
        gaps: gaps,
        automatic_closure_authorised: false,
        automatic_priority_assignment: false,
        read_only: true
      }
    end

    def self.change_review(risk_level:, plan_present:, implementation_count:)
      gaps = []
      gaps << "Risk assessment unavailable" if risk_level.blank?
      gaps << "Change plan unavailable" unless plan_present
      if implementation_count.to_i.zero?
        gaps << "No implementation records"
      end

      {
        risk_level: risk_level.presence || "NotAssessed",
        plan_present: plan_present,
        implementation_count: implementation_count,
        evidence_gaps: gaps,
        approval_inferred: false,
        successful_remediation_inferred: false
      }
    end
  end
end
