module Cmdb
  class ServiceDependencyMapper
    SOURCE = "CmdbClassificationCandidate"

    LOCK_ID = Reconciler::LOCK_ID

    def self.call(dry_run: true)
      new(dry_run: dry_run).call
    end

    def initialize(dry_run:)
      @dry_run = dry_run
    end

    def call
      raise "Development environment required" unless
        Rails.env.development?

      result = {
        dry_run: @dry_run,
        candidates: 0,
        created: 0,
        preserved: 0,
        services: {},
        services_without_candidates: []
      }

      ApplicationRecord.transaction do
        acquire_lock!

        BusinessServiceCatalogue::DEFINITIONS.each do |definition|
          service = CmdbBusinessService.find_by!(
            service_identifier: definition.fetch(:identifier)
          )

          if service.status == "Retired"
            result[:services][service.service_identifier] = 0
            next
          end

          types = definition.fetch(:types)

          items = CmdbConfigurationItem.joins(
            :cmdb_ci_type
          ).where(
            cmdb_ci_types: {
              code: types,
              active: true
            }
          ).where.not(
            status: "Retired"
          )

          count = 0

          items.find_each do |item|
            count += 1
            result[:candidates] += 1

            dependency = CmdbServiceDependency.find_or_initialize_by(
              cmdb_business_service: service,
              cmdb_configuration_item: item
            )

            if dependency.persisted?
              result[:preserved] += 1
              next
            end

            dependency.assign_attributes(
              dependency_type: "Supporting",
              status: "Inactive",
              description:
                "Classification-based candidate requiring explicit review",
              metadata: {
                "mapping_source" => SOURCE,
                "review_state" => "PendingReview",
                "ci_classification" => item.cmdb_ci_type.code,
                "evidence_basis" => "CIClassification",
                "automatically_approved" => false
              }
            )

            dependency.save!

            result[:created] += 1
          end

          result[:services][service.service_identifier] = count

          if count.zero?
            result[:services_without_candidates] <<
              service.service_identifier
          end
        end

        raise ActiveRecord::Rollback if @dry_run
      end

      result
    end

    private

    def acquire_lock!
      acquired = ApplicationRecord.connection.select_value(
        "SELECT pg_try_advisory_xact_lock(#{LOCK_ID})"
      )

      unless acquired == true || acquired == "t"
        raise "Another CMDB reconciliation is running"
      end
    end
  end
end
