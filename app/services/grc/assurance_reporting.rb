module Grc
  class AssuranceReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :grc_read
      )
    end

    def call(now: Time.current)
      approved = GrcControlTest
        .joins(:grc_assurance_review)
        .where(grc_assurance_reviews: { decision: "Approved" })

      effective = approved.where(result: "Effective").count

      conclusive = approved.where(
        result: %w[Effective PartiallyEffective Ineffective]
      ).count

      {
        total_test_plans: GrcControlTestPlan.count,
        approved_test_plans: GrcControlTestPlan.approved.count,
        overdue_test_plans: GrcControlTestPlan.approved
          .where("next_test_at < ?", now).count,
        tests_executed: GrcControlTest.count,
        tests_pending_review: GrcControlTest
          .where.missing(:grc_assurance_review).count,
        approved_tests: approved.count,
        effective_tests: effective,
        adverse_tests: approved.where(
          result: %w[PartiallyEffective Ineffective]
        ).count,
        inconclusive_tests: approved.where(result: "Inconclusive").count,
        effective_test_percentage: conclusive.zero? ? nil :
          (100.0 * effective / conclusive).round(1),
        open_findings: GrcFinding.open.count,
        critical_findings: GrcFinding.open.where(severity: "Critical").count,
        high_findings: GrcFinding.open.where(severity: "High").count,
        overdue_findings: GrcFinding.open.where("due_at < ?", now).count,
        pending_retest: GrcFinding.where(status: "PendingRetest").count,
        closed_findings: GrcFinding.where(status: "Closed").count,
        outstanding_actions: GrcRemediationAction.outstanding.count,
        overdue_actions: GrcRemediationAction.outstanding
          .where("due_at < ?", now).count,
        finding_severity: GrcFinding.open.group(:severity).count,
        finding_status: GrcFinding.group(:status).count
      }
    end
  end
end
