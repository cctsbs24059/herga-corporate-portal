module Itsm
  class BusinessServiceExposure
    MAX_TICKETS = 100

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor,
        roles: roles
      )
    end

    def call(depth: 2)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      depth = Integer(depth)

      unless depth.between?(1, 3)
        raise ArgumentError, "Invalid exposure analysis depth"
      end

      scope = ItsmTicket
        .where.not(status: %w[Resolved Closed Cancelled])
        .where(
          id: ItsmTicketCi.select(:itsm_ticket_id)
        )

      total = scope.count

      analyzer = TicketImpactAnalysis.new(
        actor: @actor,
        roles: @roles
      )

      confirmed = {}
      candidates = {}

      assessed = 0
      truncated = total > MAX_TICKETS

      scope.order(:priority, :id)
           .limit(MAX_TICKETS)
           .each do |ticket|
        result = analyzer.call(
          ticket_id: ticket.id,
          depth: depth
        )

        assessed += 1
        truncated ||= result.fetch(:truncated)

        aggregate!(
          confirmed,
          result.fetch(:confirmed_services),
          ticket
        )

        aggregate!(
          candidates,
          result.fetch(:candidate_services),
          ticket
        )
      end

      {
        assessed_at: Time.current,
        depth: depth,
        eligible_tickets: total,
        assessed_tickets: assessed,
        confirmed_services: confirmed.values.sort_by {
          |row| [ -row[:ticket_ids].size, row[:name] ]
        },
        candidate_services: candidates.values.sort_by {
          |row| [ -row[:ticket_ids].size, row[:name] ]
        },
        truncated: truncated
      }
    end

    private

    def aggregate!(destination, exposures, ticket)
      exposures.each do |exposure|
        id = exposure.fetch(:service_id)

        row = destination[id] ||= {
          service_id: id,
          identifier: exposure.fetch(:identifier),
          name: exposure.fetch(:name),
          status: exposure.fetch(:status),
          criticality: exposure.fetch(:criticality),
          ticket_ids: [],
          critical_ticket_ids: [],
          ticket_numbers: []
        }

        row[:ticket_ids] |= [ ticket.id ]
        row[:ticket_numbers] |= [ ticket.ticket_number ]

        if ticket.priority == "P1"
          row[:critical_ticket_ids] |= [ ticket.id ]
        end
      end
    end
  end
end
