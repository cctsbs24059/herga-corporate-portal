require "set"

module Itsm
  class TicketImpactAnalysis
    MAX_LINKED_ITEMS = 100
    MAX_DEPTH = 5

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      authorize!
    end

    def call(ticket_id:, depth: 3)
      authorize!

      depth = Integer(depth)

      unless depth.between?(1, MAX_DEPTH)
        raise ArgumentError, "Invalid impact analysis depth"
      end

      ticket = ItsmTicket.find(ticket_id)

      links = ticket.itsm_ticket_cis
                    .includes(:cmdb_configuration_item)
                    .order(:id)

      linked_count = links.count

      affected_ids = Set.new
      direct_items = []
      confirmed = {}
      candidates = {}
      excluded = []
      truncated = linked_count > MAX_LINKED_ITEMS

      links.limit(MAX_LINKED_ITEMS).each do |link|
        ci = link.cmdb_configuration_item

        if ci.retired?
          excluded << {
            ci_id: ci.id,
            name: ci.name,
            reason: "Retired configuration item"
          }

          next
        end

        result = Cmdb::ImpactAnalysis.call(
          ci_id: ci.id,
          depth: depth,
          include_candidates: true
        )

        direct_items << {
          ci_id: ci.id,
          identifier: ci.ci_identifier,
          name: ci.name,
          relationship_type: link.relationship_type,
          potential_ci_count: result.fetch(
            :potentially_affected_cis
          )
        }

        affected_ids.merge(
          result.fetch(:affected_ci_ids)
        )

        affected_ids.add(ci.id)

        truncated ||= result.fetch(:traversal_truncated)

        merge_exposures!(
          confirmed,
          result.fetch(:approved_service_exposures),
          ci.id
        )

        merge_exposures!(
          candidates,
          result.fetch(:candidate_service_exposures),
          ci.id
        )
      end

      active_affected_ids = CmdbConfigurationItem
        .where(id: affected_ids.to_a)
        .where.not(status: "Retired")
        .pluck(:id)

      {
        ticket_id: ticket.id,
        ticket_number: ticket.ticket_number,
        ticket_type: ticket.ticket_type,
        status: ticket.status,
        priority: ticket.priority,
        assessed_at: Time.current,
        depth: depth,
        linked_ci_count: linked_count,
        assessed_ci_count: direct_items.size,
        direct_items: direct_items,
        excluded_items: excluded,
        potentially_affected_cis: active_affected_ids.size,
        affected_ci_ids: active_affected_ids.sort,
        confirmed_services: confirmed.values.sort_by {
          |row| row.fetch(:service_id)
        },
        candidate_services: candidates.values.sort_by {
          |row| row.fetch(:service_id)
        },
        truncated: truncated,
        interpretation: "Potential dependency exposure, not confirmed service outage."
      }
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def merge_exposures!(destination, exposures, root_ci_id)
      exposures.each do |exposure|
        id = exposure.fetch(:service_id)

        row = destination[id] ||= {
          service_id: id,
          identifier: exposure.fetch(:service_identifier),
          name: exposure.fetch(:service_name),
          status: exposure.fetch(:service_status),
          criticality: exposure.fetch(:criticality),
          nearest_distance: exposure.fetch(
            :nearest_dependency_distance
          ),
          linked_root_ci_ids: []
        }

        row[:nearest_distance] = [
          row[:nearest_distance],
          exposure.fetch(:nearest_dependency_distance)
        ].min

        row[:linked_root_ci_ids] |= [ root_ci_id ]
      end
    end
  end
end
