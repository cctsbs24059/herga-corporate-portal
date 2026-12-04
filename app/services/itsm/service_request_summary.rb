module Itsm
  class ServiceRequestSummary
    def self.call(actor:, roles:)
      RequestAuthorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )

      tickets = ItsmTicket.where(
        ticket_type: "ServiceRequest"
      )

      requests = ItsmServiceRequest.all

      {
        total: tickets.count,
        outstanding: tickets.where.not(
          status: %w[Closed Cancelled Resolved]
        ).count,
        pending_approval: requests.where(
          approval_status: "Pending",
          itsm_ticket_id: tickets.where(
            status: "Pending"
          ).select(:id)
        ).count,
        assigned: tickets.where(status: "Assigned").count,
        in_fulfilment: tickets.where(status: "InProgress").count,
        fulfilled: tickets.where(status: "Resolved").count,
        closed: tickets.where(status: "Closed").count,
        cancelled: tickets.where(status: "Cancelled").count,
        rejected: requests.where(approval_status: "Rejected").count,
        catalogue_items: ItsmServiceCatalogueItem.count,
        published_items: ItsmServiceCatalogueItem.published.count,
        draft_items: ItsmServiceCatalogueItem.where(
          status: "Draft"
        ).count
      }
    end
  end
end
