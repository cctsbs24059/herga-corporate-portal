module Cybersecurity
  class IncidentReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def call
      open = CyberIncident.open

      {
        total_incidents: CyberIncident.count,
        open_incidents: open.count,
        critical_incidents: open.where(severity: "Critical").count,
        high_incidents: open.where(severity: "High").count,
        investigating: open.where(status: "Investigating").count,
        contained: open.where(status: "Contained").count,
        pending_review: open.where(status: "UnderReview").count,
        closed_incidents: CyberIncident.where(status: "Closed").count
      }
    end
  end
end
