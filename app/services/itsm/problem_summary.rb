module Itsm
  class ProblemSummary
    def self.call(actor:, roles:)
      Authorization.authorize!(actor: actor, roles: roles)

      problems = ItsmTicket.where(ticket_type: "Problem")
      outstanding = problems.where.not(
        status: %w[Resolved Closed Cancelled]
      )

      {
        total: problems.count,
        outstanding: outstanding.count,
        investigating: problems.where(status: "InProgress").count,
        critical: outstanding.where(priority: "P1").count,
        unassigned: outstanding.where(itsm_assignment_group_id: nil).count,
        root_causes: ItsmProblem.where.not(root_cause_identified_at: nil).count,
        known_errors: ItsmKnownError.count,
        published: ItsmKnownError.where(status: "Published").count,
        resolved: problems.where(status: "Resolved").count,
        closed: problems.where(status: "Closed").count
      }
    end
  end
end
