module Itsm
  class IncidentSummary
    def self.call(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles
      )

      incidents = ItsmTicket.where(ticket_type: "Incident")

      outstanding = incidents.where.not(
        status: %w[Resolved Closed Cancelled]
      )

      {
        total: incidents.count,
        outstanding: outstanding.count,
        new: incidents.where(status: "New").count,
        assigned: incidents.where(status: "Assigned").count,
        in_progress: incidents.where(status: "InProgress").count,
        pending: incidents.where(status: "Pending").count,
        resolved: incidents.where(status: "Resolved").count,
        closed: incidents.where(status: "Closed").count,
        cancelled: incidents.where(status: "Cancelled").count,
        critical: outstanding.where(priority: "P1").count,
        high: outstanding.where(priority: "P2").count,
        unassigned: outstanding.where(
          itsm_assignment_group_id: nil
        ).count,
        major_incidents: outstanding.joins(:itsm_incident)
          .where(itsm_incidents: { major_incident: true }).count,
        priority_distribution: incidents.group(:priority).count,
        status_distribution: incidents.group(:status).count
      }
    end
  end
end
