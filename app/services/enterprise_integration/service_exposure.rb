module EnterpriseIntegration
  class ServiceExposure
    def self.call(root_id:, graph:)
      unless graph.fetch(:root_configuration_item_id) == root_id
        raise ArgumentError, "Graph root mismatch"
      end

      root = CmdbConfigurationItem.readonly.find(root_id)

      distances = { root.id => 0 }

      graph.fetch(:affected_candidates).each do |candidate|
        distances[candidate.fetch(:configuration_item_id)] =
          candidate.fetch(:depth)
      end

      dependencies = CmdbServiceDependency
        .where(cmdb_configuration_item_id: distances.keys)
        .includes(:cmdb_business_service)
        .readonly
        .order(:id)

      services = {}

      dependencies.each do |dependency|
        service = dependency.cmdb_business_service
        next unless service

        entry = services[service.id] ||= {
          business_service_id: service.id,
          name: service.name,
          status: service.has_attribute?(:status) ?
            service[:status] : "Unknown",
          criticality: service.has_attribute?(:criticality) ?
            service[:criticality] : "Unknown",
          dependency_ids: [],
          configuration_item_ids: [],
          minimum_depth: distances.fetch(
            dependency.cmdb_configuration_item_id
          )
        }

        entry[:dependency_ids] << dependency.id

        entry[:configuration_item_ids] <<
          dependency.cmdb_configuration_item_id

        entry[:minimum_depth] = [
          entry[:minimum_depth],
          distances.fetch(dependency.cmdb_configuration_item_id)
        ].min
      end

      exposures = services.values.map do |entry|
        entry[:configuration_item_ids].uniq!

        entry[:exposure] =
          entry[:minimum_depth].zero? ?
            "DirectAssociation" : "TransitiveCandidate"

        entry
      end

      {
        root_configuration_item: {
          id: root.id,
          name: root.name,
          status: root.status,
          criticality: root.criticality
        },
        business_services: exposures,
        candidate_service_count: exposures.length,
        criticality_distribution:
          exposures.group_by { |entry| entry[:criticality] }
            .transform_values(&:length),
        graph_truncated: graph.fetch(:truncated),
        actual_service_disruption: "NotEstablished",
        incident_impact: "RequiresReview",
        incident_urgency: "RequiresReview",
        automatic_activation: false,
        read_only: true
      }
    end
  end
end
