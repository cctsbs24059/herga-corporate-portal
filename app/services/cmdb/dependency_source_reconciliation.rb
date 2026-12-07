module Cmdb
  class DependencySourceReconciliation
    VERSION = "1.0".freeze

    def initialize(verifier: SourceIdentityVerification.new)
      @verifier = verifier
    end

    def call(service_ids: nil)
      dependencies = CmdbServiceDependency.all

      if service_ids.present?
        dependencies = dependencies.where(
          cmdb_business_service_id: service_ids
        )
      end

      dependencies = dependencies.order(:id).to_a

      ci_ids = dependencies.map(
        &:cmdb_configuration_item_id
      ).uniq

      items = CmdbConfigurationItem.where(
        id: ci_ids
      ).index_by(&:id)

      references = CmdbSourceReference.where(
        cmdb_configuration_item_id: ci_ids
      ).order(:id).group_by(&:cmdb_configuration_item_id)

      item_results = ci_ids.sort.map do |id|
        item = items.fetch(id)

        source_results = references.fetch(id, []).map do |reference|
          @verifier.call(
            configuration_item: item,
            reference: reference
          )
        end

        active_results = source_results.select do |row|
          row[:reference_status] == "Active"
        end

        verified = active_results.any? &&
          active_results.all? do |row|
            row[:source_identity_verified]
          end

        classification =
          if active_results.empty?
            "NoActiveSourceReference"
          elsif verified
            "SourceIdentityVerified"
          else
            "SourceIdentityReviewRequired"
          end

        {
          configuration_item_id: item.id,
          name: item.name,
          lifecycle_status: item.status,
          canonical_key: item.canonical_key,
          source_reference_count: source_results.size,
          active_source_reference_count: active_results.size,
          source_identity_verified: verified,
          classification: classification,
          technical_lifecycle_verified: false,
          automatic_activation_authorised: false,
          references: source_results
        }
      end

      item_index = item_results.index_by do |row|
        row[:configuration_item_id]
      end

      dependency_results = dependencies.map do |dependency|
        item = item_index.fetch(
          dependency.cmdb_configuration_item_id
        )

        {
          dependency_id: dependency.id,
          business_service_id: dependency.cmdb_business_service_id,
          configuration_item_id: item[:configuration_item_id],
          configuration_item_name: item[:name],
          lifecycle_status: item[:lifecycle_status],
          dependency_status: dependency.status,
          dependency_type: dependency.dependency_type,
          source_identity_verified: item[:source_identity_verified],
          technical_lifecycle_verified: false,
          review_classification: item[:classification],
          automatic_dependency_approval_authorised: false
        }
      end

      all_references = item_results.flat_map do |row|
        row[:references]
      end

      {
        policy_version: VERSION,
        generated_at: Time.current.iso8601,
        summary: {
          dependencies: dependency_results.size,
          unique_configuration_items: item_results.size,
          source_references: all_references.size,
          resolved_source_records: all_references.count do |row|
            row[:source_record_resolved]
          end,
          verified_configuration_items: item_results.count do |row|
            row[:source_identity_verified]
          end,
          verified_dependency_identities: dependency_results.count do |row|
            row[:source_identity_verified]
          end,
          source_classifications: all_references.group_by do |row|
            row[:classification]
          end.transform_values(&:size),
          lifecycle_distribution: item_results.group_by do |row|
            row[:lifecycle_status]
          end.transform_values(&:size),
          automatic_activation_authorised: false,
          automatic_dependency_approval_authorised: false
        },
        configuration_items: item_results,
        dependencies: dependency_results
      }
    end
  end
end
