module Itsm
  class RecurringIncidentCandidates
    def self.call(actor:, roles:)
      Authorization.authorize!(actor: actor, roles: roles)

      ItsmTicket.where(ticket_type: "Incident")
        .where.not(status: "Cancelled")
        .where(opened_at: 90.days.ago..Time.current)
        .where.not(itsm_category_id: nil)
        .where.not(cmdb_business_service_id: nil)
        .group(:itsm_category_id, :cmdb_business_service_id)
        .having("COUNT(*) >= 2")
        .order(Arel.sql("COUNT(*) DESC"))
        .limit(50)
        .count
        .map do |(category_id, service_id), count|
          {
            category_id: category_id,
            category: ItsmCategory.find(category_id),
            service: CmdbBusinessService.find(service_id),
            incident_count: count
          }
        end
    end
  end
end
