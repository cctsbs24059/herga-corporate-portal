module EnterpriseIntegration
  class ImpactAssessment
    MAX_DEPENDENCIES = 5000

    def self.call(root_id:)
      graph = LiveDependencyGraph.call(root_id: root_id)

      root = CmdbConfigurationItem.readonly.find(root_id)

      distances = { root.id => 0 }

      graph.fetch(:affected_candidates).each do |candidate|
        distances[candidate.fetch(:configuration_item_id)] =
          candidate.fetch(:depth)
      end

      dependencies = CmdbServiceDependency
        .where(cmdb_configuration_item_id: distances.keys)
        .includes(:cmdb_business_service, :cmdb_configuration_item)
        .readonly
        .order(:id)
        .limit(MAX_DEPENDENCIES + 1)
        .to_a

      truncated = dependencies.length > MAX_DEPENDENCIES
      dependencies = dependencies.first(MAX_DEPENDENCIES)

      services = {}

      dependencies.each do |dependency|
        service = dependency.cmdb_business_service
        item = dependency.cmdb_configuration_item

        next unless service && item

        qualified = operational_dependency?(
          dependency_status: dependency.status,
          service_status: service.status,
          ci_status: item.status
        )

        entry = services[service.id] ||= {
          business_service_id: service.id,
          name: service.name,
          status: service.status,
          criticality: service.criticality,
          registered_dependencies: 0,
          operational_dependencies: 0,
          required_operational_dependencies: 0,
          dependency_types: Hash.new(0),
          dependency_statuses: Hash.new(0),
          minimum_depth: distances.fetch(item.id),
          configuration_item_ids: []
        }

        entry[:registered_dependencies] += 1
        entry[:operational_dependencies] += 1 if qualified

        if qualified && dependency.dependency_type == "Required"
          entry[:required_operational_dependencies] += 1
        end

        entry[:dependency_types][dependency.dependency_type] += 1
        entry[:dependency_statuses][dependency.status] += 1

        entry[:minimum_depth] = [
          entry[:minimum_depth],
          distances.fetch(item.id)
        ].min

        entry[:configuration_item_ids] << item.id
      end

      exposures = services.values.map do |entry|
        entry[:configuration_item_ids].uniq!

        entry[:assessment] =
          if entry[:required_operational_dependencies].positive?
            "RequiredDependencyExposure"
          elsif entry[:operational_dependencies].positive?
            "OperationalAssociationExposure"
          else
            "RegisteredAssociationOnly"
          end

        entry
      end

      qualifications = [
        "Relationship propagation is provisional and advisory.",
        "Hosting relationships indicate potential exposure, not outage.",
        "Unknown lifecycle status does not establish operational availability.",
        "Inactive dependencies are registered associations only.",
        "Required dependencies do not prove disruption without telemetry.",
        "Redundancy and failover effectiveness have not been established."
      ]

      qualifications << "Dependency traversal is incomplete." if
        graph[:truncated] || !graph[:traversal_available]

      qualifications << "Service association results are truncated." if
        truncated

      {
        root_configuration_item: {
          id: root.id,
          name: root.name,
          status: root.status,
          criticality: root.criticality
        },
        graph: graph,
        business_services: exposures,
        registered_service_candidates: exposures.length,
        operational_service_candidates:
          exposures.count do |entry|
            entry[:operational_dependencies].positive?
          end,
        required_service_candidates:
          exposures.count do |entry|
            entry[:required_operational_dependencies].positive?
          end,
        service_associations_truncated: truncated,
        priority_advice: priority_advice(
          root_status: root.status,
          root_criticality: root.criticality,
          services: exposures,
          complete: graph[:traversal_available] &&
            !graph[:truncated] && !truncated
        ),
        actual_service_disruption: "NotEstablished",
        qualifications: qualifications,
        automatic_incident_creation: false,
        automatic_priority_assignment: false,
        read_only: true
      }
    end

    def self.operational_dependency?(
      dependency_status:, service_status:, ci_status:
    )
      dependency_status == "Active" &&
        service_status == "Active" &&
        ci_status == "Active"
    end

    def self.priority_advice(
      root_status:, root_criticality:, services:, complete:
    )
      reasons = []

      reasons << "Incomplete dependency assessment" unless complete
      reasons << "Root lifecycle is not Active" unless
        root_status == "Active"

      reasons << "Root criticality is unknown" if
        root_criticality == "Unknown"

      operational = services.select do |entry|
        entry.fetch(:operational_dependencies).positive?
      end

      reasons << "No qualified operational service association" if
        operational.empty?

      if operational.any? do |entry|
        entry.fetch(:criticality) == "Unknown"
      end
        reasons << "Operational service criticality is unknown"
      end

      {
        assessment: reasons.empty? ?
          "EligibleForManualPriorityReview" :
          "InsufficientGovernedEvidence",
        reasons: reasons,
        impact: "RequiresReview",
        urgency: "RequiresReview",
        assigned_priority: nil,
        actual_outage_verified: false
      }
    end
  end
end
