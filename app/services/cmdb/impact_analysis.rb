module Cmdb
  class ImpactAnalysis
    CRITICALITY_ORDER = {
      "Critical" => 0,
      "High" => 1,
      "Medium" => 2,
      "Low" => 3,
      "Unknown" => 4
    }.freeze

    def self.call(ci_id:, depth: 5, include_candidates: false)
      new(
        ci_id: ci_id,
        depth: depth,
        include_candidates: include_candidates
      ).call
    end

    def initialize(ci_id:, depth:, include_candidates:)
      @ci_id = Integer(ci_id)
      @depth = Integer(depth)
      @include_candidates = include_candidates
    end

    def call
      root = CmdbConfigurationItem.find(@ci_id)

      graph = DependencyGraph.call(
        ci_id: root.id,
        direction: "upstream",
        depth: @depth,
        dependency_only: true
      )

      affected_ids = [
        root.id,
        *graph.fetch(:nodes).map do |node|
          node.fetch(:ci_id)
        end
      ].uniq

      distances = { root.id => 0 }

      graph.fetch(:nodes).each do |node|
        distances[node.fetch(:ci_id)] =
          node.fetch(:depth)
      end

      dependencies = CmdbServiceDependency.includes(
        :cmdb_business_service,
        :cmdb_configuration_item
      ).where(
        cmdb_configuration_item_id: affected_ids
      ).where.not(
        status: "Retired"
      )

      confirmed = []
      candidates = []

      dependencies.each do |dependency|
        service = dependency.cmdb_business_service

        next if service.status == "Retired"

        next if dependency.cmdb_configuration_item.retired?

        entry = {
          service_id: service.id,
          service_identifier: service.service_identifier,
          service_name: service.name,
          service_status: service.status,
          criticality: service.criticality,
          dependency_id: dependency.id,
          dependency_type: dependency.dependency_type,
          ci_id: dependency.cmdb_configuration_item_id,
          distance: distances.fetch(
            dependency.cmdb_configuration_item_id
          ),
          review_state:
            dependency.metadata["review_state"]
        }

        if dependency.status == "Active" &&
           dependency.metadata["review_state"] == "Approved" &&
           service.status == "Active"

          confirmed << entry

        elsif @include_candidates
          candidates << entry
        end
      end

      {
        root_ci_id: root.id,
        root_ci_name: root.name,
        maximum_depth: @depth,
        potentially_affected_cis: affected_ids.size,
        traversal_truncated: graph.fetch(:truncated),
        approved_service_exposures: aggregate(confirmed),
        candidate_service_exposures: aggregate(candidates),
        affected_ci_ids: affected_ids,
        interpretation:
          "Potential exposure only; outage and redundancy not established"
      }
    end

    private

    def aggregate(entries)
      entries.group_by do |entry|
        entry.fetch(:service_id)
      end.map do |service_id, group|
        first = group.first

        {
          service_id: service_id,
          service_identifier: first.fetch(:service_identifier),
          service_name: first.fetch(:service_name),
          service_status: first.fetch(:service_status),
          criticality: first.fetch(:criticality),
          dependency_count: group.size,
          nearest_dependency_distance:
            group.map { |entry| entry.fetch(:distance) }.min,
          dependency_types:
            group.map { |entry| entry.fetch(:dependency_type) }.uniq.sort,
          dependencies: group
        }
      end.sort_by do |entry|
        [
          CRITICALITY_ORDER.fetch(
            entry.fetch(:criticality), 99
          ),
          entry.fetch(:nearest_dependency_distance),
          entry.fetch(:service_identifier)
        ]
      end
    end
  end
end
