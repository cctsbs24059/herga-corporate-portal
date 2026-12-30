module Cmdb
  class EnterpriseResourceIdentityRegister
    def initialize(actor:, roles:)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise SecurityError, "Portal administrator required"
      end
    end

    def call
      dependencies = CmdbServiceDependency.order(:id).to_a

      ci_ids = dependencies.map(
        &:cmdb_configuration_item_id
      ).uniq

      items = CmdbConfigurationItem.where(
        id: ci_ids
      ).index_by(&:id)

      references = CmdbSourceReference.where(
        cmdb_configuration_item_id: ci_ids,
        status: "Active"
      ).group_by(&:cmdb_configuration_item_id)

      verifier = SourceIdentityVerification.new

      resources = ci_ids.sort.map do |id|
        item = items.fetch(id)

        source_rows = Array(references[id]).map do |reference|
          verification = verifier.call(
            configuration_item: item,
            reference: reference
          )

          record = reference.approved_source? ?
            reference.source_record : nil

          contract = record ? build_contract(record) : nil

          {
            source_reference_id: reference.id,
            source_record_type: reference.source_record_type,
            source_record_id: reference.source_record_id,
            source_identity_verified:
              verification[:source_identity_verified] == true,
            resource_type: contract&.fetch(:resource_type),
            identity_attributes: contract&.fetch(:attributes),
            persisted_identity: contract&.fetch(:identity),
            live_identity_verified: false
          }
        end

        complete =
          source_rows.any? &&
          source_rows.all? do |row|
            row[:source_identity_verified] &&
              row[:persisted_identity].present?
          end

        {
          configuration_item_id: id,
          configuration_item_name: item.name,
          lifecycle_status: item.status,
          identity_contract_complete: complete,
          source_references: source_rows,
          technical_lifecycle_verified: false,
          eligible_for_activation_review: false,
          automatic_activation_authorised: false
        }
      end

      resource_index = resources.index_by do |row|
        row[:configuration_item_id]
      end

      dependency_rows = dependencies.map do |dependency|
        resource = resource_index.fetch(
          dependency.cmdb_configuration_item_id
        )

        {
          dependency_id: dependency.id,
          business_service_id:
            dependency.cmdb_business_service_id,
          configuration_item_id:
            dependency.cmdb_configuration_item_id,
          dependency_status: dependency.status,
          dependency_type: dependency.dependency_type,
          identity_contract_complete:
            resource[:identity_contract_complete],
          eligible_for_dependency_review: false,
          automatic_dependency_approval_authorised: false
        }
      end

      {
        generated_at: Time.current.iso8601,
        policy_version: ResourceIdentityContract::VERSION,
        summary: {
          resources_assessed: resources.size,
          dependencies_assessed: dependency_rows.size,
          complete_identity_contracts: resources.count do |row|
            row[:identity_contract_complete]
          end,
          resource_type_distribution: resources.flat_map do |row|
            row[:source_references].map do |reference|
              reference[:resource_type] || "Unsupported"
            end
          end.tally,
          eligible_ci_activations: 0,
          eligible_dependency_approvals: 0
        },
        resources: resources,
        dependencies: dependency_rows
      }
    end

    private

    def build_contract(record)
      type = record.class.name

      attributes =
        case type
        when "DirectoryForest"
          { name: record.name }
        when "DirectoryDomain"
          { dns_name: record.dns_name }
        when "InfrastructureServiceInstance"
          {
            host: record.infrastructure_asset&.fqdn,
            instance_key: record.instance_key
          }
        when "InfrastructureTopologyResource"
          type = record.resource_type

          {
            host: record.infrastructure_asset&.fqdn,
            resource_key: record.resource_key
          }
        when "InfrastructureConfigurationResource"
          type = record.resource_type

          result = {
            host: record.infrastructure_asset&.fqdn,
            external_id: record.external_id
          }

          if type == "SMBShare"
            result[:name] = record.name
            result[:scope_name] =
              record.properties.to_h["scope_name"]
          end

          result
        else
          return nil
        end

      {
        resource_type: type,
        attributes: attributes,
        identity: ResourceIdentityContract.identity(
          resource_type: type,
          attributes: attributes
        )
      }
    end
  end
end
