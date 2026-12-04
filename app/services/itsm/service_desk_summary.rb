module Itsm
  class ServiceDeskSummary
    def self.call(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles
      )

      tickets = ItsmTicket.all
      outstanding = tickets.where.not(
        status: %w[Resolved Closed Cancelled]
      )

      measurements = ItsmSlaMeasurement.all

      {
        total: tickets.count,
        outstanding: outstanding.count,
        unassigned: outstanding.where(
          itsm_assignment_group_id: nil
        ).count,
        critical: outstanding.where(priority: "P1").count,
        incidents: outstanding.where(ticket_type: "Incident").count,
        requests: outstanding.where(ticket_type: "ServiceRequest").count,
        problems: outstanding.where(ticket_type: "Problem").count,
        active_groups: ItsmAssignmentGroup.active.count,
        active_memberships: ItsmGroupMembership.active.count,
        active_policies: ItsmSlaPolicy.active.count,
        running: measurements.where(status: "Running").count,
        met: measurements.where(status: "Met").count,
        breached: measurements.where(status: "Breached").count,
        open_breaches: measurements.where(
          status: "Breached",
          completed_at: nil
        ).count,
        approaching_breach: measurements.where(
          status: "Running"
        ).find_each.count { |m| SlaAssessment.warning?(m) },
        group_workload: outstanding.group(
          :itsm_assignment_group_id
        ).count
      }
    end
  end
end
