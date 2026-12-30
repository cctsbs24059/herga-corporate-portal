# frozen_string_literal: true

require "set"

module EnterpriseMonitoring
  class BusinessImpact
    MAX_DEPTH = 6
    MAX_NODES = 5000

    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    # CMDB dependency direction:
    # dependent CI -> supporting CI.
    #
    # Impact analysis reverses that direction.

    def self.traverse(root_id:, edges:, maximum_depth: MAX_DEPTH,
                      maximum_nodes: MAX_NODES)
      depth_limit = Integer(maximum_depth)
      node_limit = Integer(maximum_nodes)

      raise ArgumentError, "Invalid depth" unless
        depth_limit.between?(1, MAX_DEPTH)

      raise ArgumentError, "Invalid node limit" unless
        node_limit.between?(1, MAX_NODES)

      adjacency = Hash.new { |hash, key| hash[key] = [] }

      edges.sort_by { |edge| edge.fetch(:relationship_id) }.each do |edge|
        adjacency[edge.fetch(:supporting_ci_id)] << edge
      end

      visited = Set.new([ root_id ])
      queue = [ [ root_id, 0, [] ] ]
      nodes = []
      truncated = false
      repeated_edges = 0

      until queue.empty?
        current, depth, path = queue.shift

        adjacency[current].each do |edge|
          dependent = edge.fetch(:dependent_ci_id)

          if visited.include?(dependent)
            repeated_edges += 1
            next
          end

          if depth >= depth_limit || visited.size >= node_limit
            truncated = true
            next
          end

          visited.add(dependent)

          next_path = path + [ edge.fetch(:relationship_id) ]

          nodes << {
            configuration_item_id: dependent,
            depth: depth + 1,
            relationship_path: next_path
          }

          queue << [ dependent, depth + 1, next_path ]
        end
      end

      {
        root_id: root_id,
        nodes: nodes,
        repeated_edges: repeated_edges,
        truncated: truncated
      }
    end

    def call(configuration_item_ids:)
      requested = Array(configuration_item_ids).map do |id|
        Integer(id)
      end.uniq.sort

      items = CmdbConfigurationItem
        .where(retired_at: nil)
        .where.not(status: "Retired")
        .pluck(:id, :name, :status, :criticality)

      eligible = items.to_h do |id, name, status, criticality|
        [
          id,
          {
            name: name,
            status: status,
            criticality: criticality
          }
        ]
      end

      roots = requested.select { |id| eligible.key?(id) }

      types = Cmdb::DependencyGraph::DEPENDENCY_TYPES

      edges = CmdbRelationship.active
        .joins(:cmdb_relationship_type)
        .where(
          cmdb_relationship_types: {
            active: true,
            directional: true,
            code: types
          }
        )
        .pluck(:id, :source_ci_id, :target_ci_id)
        .filter_map do |id, dependent, supporting|
          next unless eligible.key?(dependent)
          next unless eligible.key?(supporting)

          {
            relationship_id: id,
            dependent_ci_id: dependent,
            supporting_ci_id: supporting
          }
        end

      graphs = roots.map do |root|
        self.class.traverse(
          root_id: root,
          edges: edges
        )
      end

      dependencies = CmdbServiceDependency.active
        .joins(:cmdb_business_service)
        .where(cmdb_business_services: { status: "Active" })
        .includes(:cmdb_business_service)
        .group_by(&:cmdb_configuration_item_id)

      assessments = []

      graphs.each do |graph|
        root = graph.fetch(:root_id)

        nodes = [ {
          configuration_item_id: root,
          depth: 0,
          relationship_path: []
        } ] + graph.fetch(:nodes)

        nodes.each do |node|
          ci_id = node.fetch(:configuration_item_id)

          Array(dependencies[ci_id]).each do |dependency|
            service = dependency.cmdb_business_service

            assessments << {
              business_service_id: service.id,
              business_service_name: service.name,
              business_criticality: service.criticality,
              root_configuration_item_id: root,
              root_name: eligible.fetch(root).fetch(:name),
              dependent_configuration_item_id: ci_id,
              dependent_name: eligible.fetch(ci_id).fetch(:name),
              dependency_id: dependency.id,
              dependency_type: dependency.dependency_type,
              relationship_path: node.fetch(:relationship_path),
              depth: node.fetch(:depth),
              linkage: node.fetch(:depth).zero? ? "Direct" : "Indirect",
              classification: "Potential dependency exposure"
            }
          end
        end
      end

      {
        evaluated_roots: roots,
        excluded_roots: requested - roots,
        traversals: graphs,
        dependency_relationship_types: types,
        assessments: assessments.uniq,
        business_service_ids: assessments.map do |row|
          row.fetch(:business_service_id)
        end.uniq.sort,
        truncated: graphs.any? { |graph| graph.fetch(:truncated) },
        confirmed_outage: false,
        confirmed_root_cause: false
      }
    end
  end
end
