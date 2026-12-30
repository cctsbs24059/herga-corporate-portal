module Itsm
  class ConfigurationItemHistory
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      authorize!
    end

    def call(ci_id:, ticket_type: nil)
      authorize!

      ci = CmdbConfigurationItem.find(ci_id)

      links = ItsmTicketCi.where(
        cmdb_configuration_item_id: ci.id
      )

      scope = ItsmTicket.where(
        id: links.select(:itsm_ticket_id)
      )

      distribution = scope.group(:ticket_type).count

      if ticket_type.present?
        unless %w[Incident ServiceRequest Problem].include?(ticket_type)
          raise ArgumentError, "Invalid ticket classification"
        end

        scope = scope.where(ticket_type: ticket_type)
      end

      {
        configuration_item: ci,
        total: scope.count,
        outstanding: scope.where.not(
          status: %w[Resolved Closed Cancelled]
        ).count,
        critical: scope.where(priority: "P1").count,
        distribution: distribution,
        tickets: scope.includes(:itsm_assignment_group)
                      .order(opened_at: :desc, id: :desc)
      }
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end
  end
end
