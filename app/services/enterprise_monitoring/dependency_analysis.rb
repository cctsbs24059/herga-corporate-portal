require "set"

module EnterpriseMonitoring
  class DependencyAnalysis
    MAX_DEPTH = 10
    MAX_NODES = 5000

    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def call(configuration_item_id:, relationship_type_ids:,
             direction: "upstream", maximum_depth: 5)
      unless %w[upstream downstream].include?(direction)
        raise ArgumentError, "Invalid traversal direction"
      end

      depth = Integer(maximum_depth)

      unless depth.between?(1, MAX_DEPTH)
        raise ArgumentError, "Invalid traversal depth"
      end

      type_ids = Array(relationship_type_ids)
        .map { |id| Integer(id) }
        .uniq

      raise ArgumentError, "Relationship types required" if type_ids.empty?

      unless CmdbRelationshipType.where(id: type_ids).count ==
          type_ids.size
        raise ArgumentError, "Unknown relationship type"
      end

      root = CmdbConfigurationItem.find(configuration_item_id)

      unless Health.eligible_ci?(root)
        raise ArgumentError, "Configuration item is ineligible"
      end

      relationships = CmdbRelationship.active.where(
        cmdb_relationship_type_id: type_ids
      )

      source_column, target_column =
        if direction == "upstream"
          [ :target_ci_id, :source_ci_id ]
        else
          [ :source_ci_id, :target_ci_id ]
        end

      visited = Set.new([ root.id ])
      frontier = [ root.id ]
      records = []
      repeated_edges = 0
      truncated = false

      1.upto(depth) do |level|
        break if frontier.empty?

        edges = relationships
          .where(source_column => frontier)
          .order(:id)
          .limit(MAX_NODES + 1)
          .to_a

        if edges.size > MAX_NODES
          truncated = true
          edges = edges.first(MAX_NODES)
        end

        candidate_ids = edges.map do |edge|
          edge.public_send(target_column)
        end.uniq

        eligible = CmdbConfigurationItem
          .where(id: candidate_ids)
          .select { |ci| Health.eligible_ci?(ci) }
          .index_by(&:id)

        next_frontier = []

        edges.each do |edge|
          candidate_id = edge.public_send(target_column)
          candidate = eligible[candidate_id]

          next unless candidate

          if visited.include?(candidate_id)
            repeated_edges += 1
            next
          end

          if visited.size >= MAX_NODES
            truncated = true
            break
          end

          visited.add(candidate_id)
          next_frontier << candidate_id

          records << {
            configuration_item_id: candidate_id,
            name: candidate.name,
            depth: level,
            relationship_id: edge.id,
            relationship_type_id:
              edge.cmdb_relationship_type_id,
            predecessor_id:
              edge.public_send(source_column)
          }
        end

        frontier = next_frontier

        break if visited.size >= MAX_NODES
      end

      if frontier.any? &&
          relationships.where(source_column => frontier).exists?
        truncated = true
      end

      service_ids = CmdbServiceDependency
        .where(
          status: "Active",
          cmdb_configuration_item_id: visited.to_a
        )
        .pluck(:cmdb_business_service_id)
        .uniq

      services = CmdbBusinessService
        .where(id: service_ids, status: "Active")
        .order(:id)
        .map do |service|
          {
            id: service.id,
            name: service.name,
            criticality: service.criticality
          }
        end

      {
        root_configuration_item_id: root.id,
        direction: direction,
        relationship_type_ids: type_ids,
        maximum_depth: depth,
        discovered_configuration_items: records.size,
        repeated_edges: repeated_edges,
        truncated: truncated,
        configuration_items: records,
        potentially_affected_business_services: services,
        confirmed_root_cause: false
      }
    end
  end
end
