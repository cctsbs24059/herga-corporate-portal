require "set"

module EnterpriseIntegration
  class DependencyGraph
    MAX_DEPTH = 8
    MAX_NODES = 500
    MAX_EDGES = 5000

    def self.call(root_id:, edges:, max_depth: MAX_DEPTH,
                  max_nodes: MAX_NODES)
      new(
        root_id: root_id,
        edges: edges,
        max_depth: max_depth,
        max_nodes: max_nodes
      ).call
    end

    def initialize(root_id:, edges:, max_depth:, max_nodes:)
      unless root_id.is_a?(Integer) && root_id.positive?
        raise ArgumentError, "Invalid root identifier"
      end

      unless max_depth.is_a?(Integer) &&
             max_depth.between?(1, MAX_DEPTH)
        raise ArgumentError, "Invalid traversal depth"
      end

      unless max_nodes.is_a?(Integer) &&
             max_nodes.between?(1, MAX_NODES)
        raise ArgumentError, "Invalid node limit"
      end

      unless edges.is_a?(Array) && edges.length <= MAX_EDGES
        raise ArgumentError, "Invalid or excessive edge population"
      end

      @root_id = root_id
      @max_depth = max_depth
      @max_nodes = max_nodes
      @adjacency = Hash.new { |hash, key| hash[key] = [] }

      edges.each do |edge|
        provider = edge.fetch(:provider_id)
        dependent = edge.fetch(:dependent_id)

        unless [ provider, dependent ].all? do |id|
          id.is_a?(Integer) && id.positive?
        end
          raise ArgumentError, "Invalid dependency endpoint"
        end

        @adjacency[provider] << dependent
      end

      @adjacency.each_value do |nodes|
        nodes.uniq!
        nodes.sort!
      end
    end

    def call
      distances = { @root_id => 0 }
      parents = {}
      queue = [ @root_id ]
      truncated = false

      until queue.empty?
        current = queue.shift
        depth = distances.fetch(current)

        @adjacency[current].each do |dependent|
          next if distances.key?(dependent)

          if depth >= @max_depth ||
             distances.length >= @max_nodes
            truncated = true
            next
          end

          distances[dependent] = depth + 1
          parents[dependent] = current
          queue << dependent
        end
      end

      nodes = distances.filter_map do |id, depth|
        next if id == @root_id

        {
          configuration_item_id: id,
          depth: depth,
          exposure: depth == 1 ? "Direct" : "Indirect",
          path: path_for(id, parents)
        }
      end

      cycles = cycle_edges(distances.keys.to_set)

      {
        root_configuration_item_id: @root_id,
        affected_candidates: nodes,
        direct_count: nodes.count { |node| node[:depth] == 1 },
        indirect_count: nodes.count { |node| node[:depth] > 1 },
        candidate_count: nodes.length,
        cycle_edges: cycles,
        cycle_detected: cycles.any?,
        truncated: truncated,
        maximum_depth: @max_depth,
        maximum_nodes: @max_nodes,
        assessment: "PotentialExposure",
        read_only: true
      }
    end

    private

    def path_for(id, parents)
      path = [ id ]

      while parents.key?(id)
        id = parents.fetch(id)
        path << id
      end

      path.reverse
    end

    def cycle_edges(visited)
      colours = {}
      cycles = []

      visit = lambda do |id|
        colours[id] = :visiting

        @adjacency[id].each do |dependent|
          next unless visited.include?(dependent)

          case colours[dependent]
          when :visiting
            cycles << {
              provider_id: id,
              dependent_id: dependent
            }
          when :complete
            next
          else
            visit.call(dependent)
          end
        end

        colours[id] = :complete
      end

      visited.each do |id|
        visit.call(id) unless colours.key?(id)
      end

      cycles.uniq
    end
  end
end
