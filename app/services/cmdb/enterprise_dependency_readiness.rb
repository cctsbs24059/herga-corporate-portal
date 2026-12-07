require "digest"
require "json"

module Cmdb
  class EnterpriseDependencyReadiness
    VERSION = "1.0".freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = Array(roles).map(&:to_s)

      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      raise SecurityError, "Portal administrator required" unless
        @roles.include?("portal_admin")
    end

    def call
      dependencies = CmdbServiceDependency.order(:id).to_a

      item_ids = dependencies.map(
        &:cmdb_configuration_item_id
      ).uniq

      items = CmdbConfigurationItem.where(
        id: item_ids
      ).index_by(&:id)

      services = CmdbBusinessService.where(
        id: dependencies.map(&:cmdb_business_service_id).uniq
      ).index_by(&:id)

      references = CmdbSourceReference.where(
        cmdb_configuration_item_id: item_ids
      ).order(:id).group_by(&:cmdb_configuration_item_id)

      verifier = Cmdb::SourceIdentityVerification.new

      item_rows = item_ids.sort.map do |item_id|
        item = items.fetch(item_id)

        active_references = Array(
          references[item_id]
        ).select { |reference| reference.status == "Active" }

        identity_results = active_references.map do |reference|
          verifier.call(
            configuration_item: item,
            reference: reference
          )
        end

        identity_verified = identity_results.any? &&
          identity_results.all? do |result|
            result[:source_identity_verified] == true
          end

        source_types = active_references.map(
          &:source_record_type
        ).uniq.sort

        # No positive technical evidence adapter is connected yet.
        # Persisted identity matches are not operational observations.
        policy_results = source_types.map do |source_type|
          Cmdb::ResourceLifecyclePolicy.assess(
            lifecycle_status: item.status,
            source_identity_verified: identity_verified,
            source_record_type: source_type,
            evidence: nil
          )
        end

        blockers = policy_results.flat_map do |result|
          result.fetch(:blockers)
        end.uniq

        blockers << "ActiveSourceReferenceMissing" if
          active_references.empty?

        blockers << "TechnicalEvidenceAdapterPending"

        row = {
          configuration_item_id: item.id,
          configuration_item_name: item.name,
          lifecycle_status: item.status,
          source_record_types: source_types,
          source_reference_count: active_references.length,
          source_identity_verified: identity_verified,
          required_evidence_kinds: policy_results.filter_map do |result|
            result[:required_evidence_kind]
          end.uniq,
          technical_lifecycle_verified: false,
          eligible_for_activation_review: false,
          blockers: blockers.uniq.sort,
          automatic_activation_authorised: false
        }

        row.merge(
          review_digest: Digest::SHA256.hexdigest(
            JSON.generate(row)
          )
        )
      end

      item_index = item_rows.index_by do |row|
        row.fetch(:configuration_item_id)
      end

      dependency_rows = dependencies.map do |dependency|
        item = item_index.fetch(
          dependency.cmdb_configuration_item_id
        )

        service = services.fetch(
          dependency.cmdb_business_service_id
        )

        blockers = []

        blockers << "ConfigurationItemNotActive" unless
          item[:lifecycle_status] == "Active"

        blockers << "SourceIdentityUnverified" unless
          item[:source_identity_verified]

        blockers << "TechnicalLifecycleUnverified" unless
          item[:technical_lifecycle_verified]

        blockers << "DependencyNotInactive" unless
          dependency.status == "Inactive"

        blockers << "BusinessServiceRetired" if
          service.status == "Retired"

        {
          dependency_id: dependency.id,
          business_service_id: service.id,
          business_service_name: service.name,
          business_service_status: service.status,
          configuration_item_id: item[:configuration_item_id],
          configuration_item_name: item[:configuration_item_name],
          lifecycle_status: item[:lifecycle_status],
          dependency_type: dependency.dependency_type,
          dependency_status: dependency.status,
          source_identity_verified: item[:source_identity_verified],
          eligible_for_dependency_review: false,
          blockers: blockers,
          automatic_dependency_approval_authorised: false
        }
      end

      {
        policy_version: VERSION,
        generated_at: Time.current.iso8601,
        summary: {
          dependencies: dependency_rows.length,
          configuration_items: item_rows.length,
          verified_source_identities: item_rows.count do |row|
            row[:source_identity_verified]
          end,
          technical_lifecycle_verified: 0,
          eligible_ci_activations: 0,
          eligible_dependency_approvals: 0,
          lifecycle_distribution: item_rows.group_by do |row|
            row[:lifecycle_status]
          end.transform_values(&:length),
          blocker_distribution: item_rows.flat_map do |row|
            row[:blockers]
          end.tally,
          automatic_activation_authorised: false,
          automatic_dependency_approval_authorised: false
        },
        configuration_items: item_rows,
        dependencies: dependency_rows
      }
    end
  end
end
