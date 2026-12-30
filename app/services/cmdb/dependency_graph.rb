require "set"

module Cmdb
  class DependencyGraph
    MAX_DEPTH = 10
    MAX_NODES = 5000

    # Direction is explicitly dependent -> supporting CI.
    # Structural and trust relationships are excluded from
    # dependency-only traversal unless separately verified.
    DEPENDENCY_TYPES = %w[
      depends_on
      runs_on
      hosted_on
      uses_database
      stores_on
      authenticates_via
      resolves_via
      routes_through
    ].freeze

    def self.call(
      ci_id:,
      direction: "downstream",
      depth: 3,
      dependency_only: true
    )
      new(
        ci_id: ci_id,
        direction: direction,
        depth: depth,
        dependency_only: dependency_only
      ).call
    end

    def initialize(ci_id:, direction:, depth:, dependency_only:)
      @ci_id = Integer(ci_id)
      @direction = direction.to_s
      @depth = Integer(depth)
      @dependency_only = dependency_only

      raise ArgumentError, "Invalid direction" unless
        %w[upstream downstream].include?(@direction)

      raise ArgumentError, "Invalid depth" unless
        @depth.between?(1, MAX_DEPTH)
    end

    def call
      root = CmdbConfigurationItem.find(@ci_id)

      relationships = CmdbRelationship.active.joins(
        :cmdb_relationship_type
      ).where(
        cmdb_relationship_types: { active: true }
      )

      if @dependency_only
        relationships = relationships.where(
          cmdb_relationship_types: {
            code: DEPENDENCY_TYPES
          }
        )
      end

      edges = relationships.pluck(
        :id,
        :source_ci_id,
        :target_ci_id,
        "cmdb_relationship_types.code"
      )

      adjacency = Hash.new do |hash, key|
        hash[key] = []
      end

      edges.each do |id, source, target, type|
        from, to =
          if @direction == "downstream"
            [ source, target ]
          else
            [ target, source ]
          end

        adjacency[from] << {
          relationship_id: id,
          ci_id: to,
          relationship_type: type
        }
      end

      visited = Set.new([ root.id ])

      queue = [ [ root.id, 0 ] ]

      results = []

      truncated = false

      until queue.empty?
        current, level = queue.shift

        next if level >= @depth

        adjacency[current].each do |edge|
          target = edge.fetch(:ci_id)

          next if visited.include?(target)

          if visited.size >= MAX_NODES
            truncated = true
            break
          end

          visited.add(target)

          results << edge.merge(
            depth: level + 1,
            reached_from_ci_id: current
          )

          queue << [ target, level + 1 ]
        end

        break if truncated
      end

      {
        root_ci_id: root.id,
        direction: @direction,
        dependency_only: @dependency_only,
        maximum_depth: @depth,
        reached_count: results.size,
        truncated: truncated,
        nodes: results
      }
    end
  end
end
