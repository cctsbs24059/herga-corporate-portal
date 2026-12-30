module Cybersecurity
  class Reporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )
    end

    def call(now: Time.current)
      findings = CyberFinding.open

      {
        vulnerabilities: CyberVulnerability.count,
        total_findings: CyberFinding.count,
        open_findings: findings.count,
        critical_findings: findings.where(priority: "Critical").count,
        high_findings: findings.where(priority: "High").count,
        overdue_findings: findings.where("due_at < ?", now).count,
        affected_configuration_items:
          findings.distinct.count(:cmdb_configuration_item_id),
        closed_findings: CyberFinding.where(status: "Closed").count,
        pending_retests:
          findings.where(status: "PendingRetest").count,
        current_exceptions:
          findings.joins(:cyber_risk_exceptions)
            .where(cyber_risk_exceptions: { revoked_at: nil })
            .where("cyber_risk_exceptions.expires_at > ?", now)
            .distinct.count,
        pending_exceptions:
          findings.where.not(exception_requested_at: nil).count,
        recurring_findings:
          findings.where("recurrence_count > 0").count,
        failed_verifications:
          CyberVerification.where(result: "Failed").count,
        priority_distribution: findings.group(:priority).count,
        status_distribution: CyberFinding.group(:status).count
      }
    end
  end
end
