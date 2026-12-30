module Cmdb
  class EnterpriseResourceAssurance
    def initialize(actor:, roles:, now: Time.current)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise SecurityError, "Portal administrator required"
      end

      @actor = actor
      @roles = roles
      @now = now
    end

    def call
      identity = EnterpriseResourceIdentityRegister.new(
        actor: @actor,
        roles: @roles
      ).call

      technical = TechnicalEvidenceReport.new(
        actor: @actor,
        roles: @roles,
        now: @now
      ).call

      technical_index = technical.fetch(:resources).index_by do |row|
        row.fetch(:configuration_item_id)
      end

      resources = identity.fetch(:resources).map do |row|
        id = row.fetch(:configuration_item_id)

        technical_row = technical_index[id]

        observations =
          technical_row ?
            technical_row.fetch(:observations) : []

        assessment = ResourceAssurancePolicy.assess(
          identity_complete:
            row.fetch(:identity_contract_complete),
          observations: observations,
          lifecycle_status: row.fetch(:lifecycle_status),
          now: @now
        )

        row.merge(
          resource_types: row.fetch(:source_references).map do |ref|
            ref[:resource_type] || "Unsupported"
          end.uniq.sort,
          classification: assessment.fetch(:classification),
          blockers: assessment.fetch(:blockers),
          observation_count: observations.size,
          evidence_gate_satisfied:
            assessment.fetch(:evidence_gate_satisfied),
          technical_evidence: assessment.fetch(:observations),
          eligible_for_activation_review: false,
          automatic_activation_authorised: false
        )
      end

      resource_index = resources.index_by do |row|
        row.fetch(:configuration_item_id)
      end

      dependencies = identity.fetch(:dependencies).map do |row|
        resource = resource_index.fetch(
          row.fetch(:configuration_item_id)
        )

        row.merge(
          configuration_item_name:
            resource.fetch(:configuration_item_name),
          resource_classification:
            resource.fetch(:classification),
          blockers: resource.fetch(:blockers),
          evidence_gate_satisfied:
            resource.fetch(:evidence_gate_satisfied),
          eligible_for_dependency_review: false,
          automatic_dependency_approval_authorised: false
        )
      end

      services = CmdbBusinessService.order(:id).map do |service|
        rows = dependencies.select do |dependency|
          dependency.fetch(:business_service_id) == service.id
        end

        {
          business_service_id: service.id,
          name: service.name,
          status: service.status,
          criticality: service.criticality,
          dependencies: rows.size,
          complete_identity_contracts: rows.count do |row|
            row.fetch(:identity_contract_complete)
          end,
          evidence_gate_satisfied: rows.count do |row|
            row.fetch(:evidence_gate_satisfied)
          end,
          active_dependencies: rows.count do |row|
            row.fetch(:dependency_status) == "Active"
          end,
          eligible_dependency_approvals: 0,
          automatic_service_activation_authorised: false
        }
      end

      {
        generated_at: @now.iso8601,
        policy_version: ResourceAssurancePolicy::VERSION,
        summary: {
          resources_assessed: resources.size,
          dependencies_assessed: dependencies.size,
          business_services_assessed: services.size,
          complete_identity_contracts: resources.count do |row|
            row.fetch(:identity_contract_complete)
          end,
          evidence_gate_satisfied: resources.count do |row|
            row.fetch(:evidence_gate_satisfied)
          end,
          resources_with_observations: resources.count do |row|
            row.fetch(:observation_count).positive?
          end,
          classification_distribution:
            resources.map do |row|
              row.fetch(:classification)
            end.tally,
          blocker_distribution:
            resources.flat_map do |row|
              row.fetch(:blockers)
            end.tally,
          eligible_ci_activations: 0,
          eligible_dependency_approvals: 0,
          automatic_activation_authorised: false,
          automatic_dependency_approval_authorised: false
        },
        resources: resources,
        dependencies: dependencies,
        business_services: services
      }
    end
  end
end
