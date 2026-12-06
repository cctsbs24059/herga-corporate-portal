module EnterpriseMonitoring
  class ServiceHealth
    DETERMINATE = %w[Healthy Degraded Unavailable].freeze

    def self.classify(statuses)
      values = Array(statuses)

      return "Unassessed" if values.empty?

      if values.include?("Unavailable")
        "PotentiallyAffected"
      elsif values.include?("Degraded")
        "PotentiallyDegraded"
      elsif values.all? { |status| status == "Healthy" }
        "HealthyEvidence"
      else
        "InsufficientEvidence"
      end
    end

    def initialize(freshness:)
      @freshness = freshness
    end

    def call
      evidence = @freshness.fetch(:targets)
        .select do |target|
          target[:classification] == "Current"
        end
        .group_by { |target| target[:configuration_item_id] }

      services = CmdbBusinessService
        .where(status: "Active")
        .order(:name)
        .map do |service|

        ci_ids = CmdbServiceDependency
          .where(
            cmdb_business_service_id: service.id,
            status: "Active"
          )
          .joins(:cmdb_configuration_item)
          .where(
            cmdb_configuration_items: {
              retired_at: nil,
              status: %w[Active Unknown]
            }
          )
          .distinct
          .pluck(:cmdb_configuration_item_id)

        covered = 0

        statuses = ci_ids.map do |ci_id|
          observations = evidence.fetch(ci_id, [])

          values = observations.map do |record|
            record[:health_status]
          end

          determinate = values.select do |status|
            DETERMINATE.include?(status)
          end

          covered += 1 if determinate.any?

          if values.include?("Unavailable")
            "Unavailable"
          elsif values.include?("Degraded")
            "Degraded"
          elsif values.any? &&
              values.all? { |status| status == "Healthy" }
            "Healthy"
          else
            "Unknown"
          end
        end

        {
          business_service_id: service.id,
          business_service_name: service.name,
          dependency_configuration_items: ci_ids.size,
          covered_configuration_items: covered,
          coverage_percentage:
            ci_ids.empty? ? nil :
              (100.0 * covered / ci_ids.size).round(2),
          health_classification: self.class.classify(statuses)
        }
      end

      {
        active_business_services: services.size,
        planned_business_services:
          CmdbBusinessService.where(status: "Planned").count,
        classifications: services
          .group_by { |service| service[:health_classification] }
          .transform_values(&:size),
        services: services
      }
    end
  end
end
