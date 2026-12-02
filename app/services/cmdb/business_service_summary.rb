module Cmdb
  class BusinessServiceSummary
    def self.call
      services = CmdbBusinessService.order(
        :service_identifier
      ).to_a

      dependencies = CmdbServiceDependency.all.group_by(
        &:cmdb_business_service_id
      )

      rows = services.map do |service|
        records = dependencies.fetch(service.id, [])

        approved = records.count do |dependency|
          dependency.status == "Active" &&
            dependency.metadata["review_state"] == "Approved"
        end

        pending = records.count do |dependency|
          dependency.status == "Inactive" &&
            dependency.metadata["review_state"] == "PendingReview"
        end

        {
          service_id: service.id,
          service_identifier: service.service_identifier,
          name: service.name,
          status: service.status,
          criticality: service.criticality,
          dependency_records: records.size,
          approved_dependencies: approved,
          pending_candidates: pending,
          business_owner_assigned: service.business_owner.present?,
          technical_owner_assigned: service.technical_owner.present?,
          support_group_assigned: service.support_group.present?,
          recovery_time_defined: !service.recovery_time_minutes.nil?,
          recovery_point_defined: !service.recovery_point_minutes.nil?
        }
      end

      {
        business_services: services.size,
        active_business_services:
          services.count { |service| service.status == "Active" },
        planned_business_services:
          services.count { |service| service.status == "Planned" },
        dependency_records:
          rows.sum { |row| row.fetch(:dependency_records) },
        approved_dependencies:
          rows.sum { |row| row.fetch(:approved_dependencies) },
        pending_candidates:
          rows.sum { |row| row.fetch(:pending_candidates) },
        services_without_approved_dependencies:
          rows.count { |row| row.fetch(:approved_dependencies).zero? },
        services_without_dependency_records:
          rows.count { |row| row.fetch(:dependency_records).zero? },
        services_without_business_owner:
          rows.count { |row| !row.fetch(:business_owner_assigned) },
        services_without_technical_owner:
          rows.count { |row| !row.fetch(:technical_owner_assigned) },
        services_without_recovery_objectives:
          rows.count do |row|
            !row.fetch(:recovery_time_defined) ||
              !row.fetch(:recovery_point_defined)
          end,
        services: rows
      }
    end

    def self.print_result(result)
      result.except(:services).each do |key, value|
        puts "#{key}: #{value}"
      end

      puts
      puts "ENTERPRISE BUSINESS SERVICE CATALOGUE"
      puts "-" * 60

      result.fetch(:services).each do |service|
        puts [
          service.fetch(:service_identifier),
          service.fetch(:name),
          service.fetch(:status),
          service.fetch(:criticality),
          "Approved=#{service.fetch(:approved_dependencies)}",
          "Pending=#{service.fetch(:pending_candidates)}"
        ].join(" | ")
      end
    end
  end
end
