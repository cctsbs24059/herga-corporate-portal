module EnterpriseIntegration
  class LiveDependencyGraph
    EXCLUDED_CI_STATUSES = %w[Inactive Retired].freeze

    def self.call(root_id:)
      root = CmdbConfigurationItem.readonly.find(root_id)

      if EXCLUDED_CI_STATUSES.include?(root.status)
        return unavailable(root, "RootLifecycleExcluded")
      end

      relation = CmdbRelationship.active
        .joins(:cmdb_relationship_type, :source_ci, :target_ci)
        .where(
          cmdb_relationship_types: {
            code: RelationshipPolicy.codes,
            active: true,
            directional: true
          }
        )
        .includes(:cmdb_relationship_type, :source_ci, :target_ci)
        .readonly
        .order(:id)

      records = relation.limit(
        DependencyGraph::MAX_EDGES + 1
      ).to_a

      if records.length > DependencyGraph::MAX_EDGES
        return unavailable(root, "RelationshipPopulationLimit")
      end

      edges = []
      evidence = []
      excluded = Hash.new(0)

      records.each do |record|
        source = record.source_ci
        target = record.target_ci
        type = record.cmdb_relationship_type

        if EXCLUDED_CI_STATUSES.include?(source.status) ||
           EXCLUDED_CI_STATUSES.include?(target.status)
          excluded["EndpointLifecycleExcluded"] += 1
          next
        end

        edge = RelationshipPolicy.call(
          code: type.code,
          source_id: source.id,
          target_id: target.id,
          status: record.status,
          active: type.active,
          directional: type.directional,
          name: type.name,
          inverse_name: type.inverse_name
        )

        unless edge
          excluded["PolicyContractExcluded"] += 1
          next
        end

        edges << edge

        evidence << edge.merge(
          relationship_id: record.id,
          relationship_type: type.code,
          source_system: record.source_system
        )
      end

      graph = DependencyGraph.call(
        root_id: root.id,
        edges: edges
      )

      ids = graph[:affected_candidates].map do |entry|
        entry.fetch(:configuration_item_id)
      end

      items = CmdbConfigurationItem
        .where(id: ids)
        .readonly
        .index_by(&:id)

      evidence_by_edge = evidence.group_by do |entry|
        [
          entry.fetch(:provider_id),
          entry.fetch(:dependent_id)
        ]
      end

      candidates = graph[:affected_candidates].map do |entry|
        item = items.fetch(entry[:configuration_item_id])

        path_evidence = entry[:path].each_cons(2).map do |pair|
          {
            provider_id: pair.first,
            dependent_id: pair.last,
            relationships: evidence_by_edge.fetch(pair)
          }
        end

        entry.merge(
          name: item.name,
          status: item.status,
          criticality: item.criticality,
          path_evidence: path_evidence
        )
      end

      graph.merge(
        affected_candidates: candidates,
        root_status: root.status,
        eligible_relationship_records: evidence.length,
        excluded_relationship_records: excluded,
        policy_codes: RelationshipPolicy.codes,
        policy_status: RelationshipPolicy.status,
        traversal_available: true,
        actual_outage_established: false
      )
    end

    def self.unavailable(root, reason)
      DependencyGraph.call(
        root_id: root.id,
        edges: []
      ).merge(
        root_status: root.status,
        traversal_available: false,
        unavailable_reason: reason,
        eligible_relationship_records: 0,
        excluded_relationship_records: {},
        policy_codes: RelationshipPolicy.codes,
        policy_status: RelationshipPolicy.status,
        actual_outage_established: false
      )
    end

    private_class_method :unavailable
  end
end
