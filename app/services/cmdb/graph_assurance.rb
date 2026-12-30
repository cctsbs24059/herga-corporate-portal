require "set"

module Cmdb
  class GraphAssurance
    def self.call
      new.call
    end

    def call
      item_ids = CmdbConfigurationItem.pluck(:id)

      relationships = CmdbRelationship.active.joins(
        :cmdb_relationship_type
      ).where(
        cmdb_relationship_types: { active: true }
      )

      structural_edges = relationships.pluck(
        :source_ci_id,
        :target_ci_id
      )

      connected = structural_edges.flatten.to_set

      dependency_edges = relationships.where(
        cmdb_relationship_types: {
          code: DependencyGraph::DEPENDENCY_TYPES
        }
      ).pluck(
        :source_ci_id,
        :target_ci_id
      )

      cycles = strongly_connected_components(
        item_ids,
        dependency_edges
      ).select do |component|
        component.size > 1
      end

      disconnected = item_ids.reject do |id|
        connected.include?(id)
      end

      {
        configuration_items: item_ids.size,
        active_relationships: structural_edges.size,
        dependency_edges: dependency_edges.size,
        connected_configuration_items: connected.size,
        disconnected_configuration_items: disconnected.size,
        disconnected_ci_ids: disconnected.sort,
        cyclic_dependency_components: cycles.size,
        cyclic_configuration_items: cycles.flatten.uniq.size,
        cycle_components: cycles
      }
    end

    private

    # Iterative Kosaraju algorithm.
    # Avoids recursion limits on large dependency graphs.
    def strongly_connected_components(nodes, edges)
      forward = Hash.new { |hash, key| hash[key] = [] }
      reverse = Hash.new { |hash, key| hash[key] = [] }

      edges.each do |source, target|
        forward[source] << target
        reverse[target] << source
      end

      visited = Set.new
      finished = []

      nodes.each do |root|
        next if visited.include?(root)

        stack = [ [ root, false ] ]

        until stack.empty?
          node, expanded = stack.pop

          if expanded
            finished << node
            next
          end

          next if visited.include?(node)

          visited.add(node)

          stack << [ node, true ]

          forward[node].reverse_each do |target|
            stack << [ target, false ] unless
              visited.include?(target)
          end
        end
      end

      assigned = Set.new
      components = []

      finished.reverse_each do |root|
        next if assigned.include?(root)

        component = []
        stack = [ root ]

        until stack.empty?
          node = stack.pop

          next if assigned.include?(node)

          assigned.add(node)
          component << node

          reverse[node].each do |target|
            stack << target unless
              assigned.include?(target)
          end
        end

        components << component.sort
      end

      components.sort_by(&:first)
    end
  end
end
