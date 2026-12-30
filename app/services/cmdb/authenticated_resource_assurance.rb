require "json"
require "digest"
require "time"

module Cmdb
  class AuthenticatedResourceAssurance
    VERSION = "1.2".freeze

    def initialize(actor:, roles:, now: Time.current)
      GovernanceAuthorization.authorize!(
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
      scopes = CmdbResourceCollectorScope.active
        .includes(
          :cmdb_configuration_item,
          :cmdb_source_reference,
          :enterprise_collector_target
        ).order(:id).to_a

      latest = {}

      CmdbResourceEvidenceObservation
        .includes(:cmdb_resource_evidence_execution)
        .where(cmdb_resource_collector_scope_id: scopes.map(&:id))
        .order(observed_at: :desc, id: :desc)
        .each do |observation|
        latest[observation.cmdb_resource_collector_scope_id] ||=
          observation
      end

      rows = scopes.map do |scope|
        assess(scope, latest[scope.id])
      end

      services = CmdbBusinessService.order(:id).map do |service|
        dependencies = CmdbServiceDependency.where(
          cmdb_business_service_id: service.id
        )

        ids = dependencies.pluck(:cmdb_configuration_item_id)

        covered = rows.select do |row|
          ids.include?(row[:configuration_item_id])
        end

        {
          name: service.name,
          status: service.status,
          dependencies: ids.size,
          authorised_resources: covered.size,
          authenticated_resources: covered.count do |row|
            row[:authenticated_evidence]
          end,
          current_positive_states: covered.count do |row|
            row[:current_positive_state]
          end
        }
      end

      {
        generated_at: @now.iso8601,
        policy_version: VERSION,
        summary: {
          authorised_resources: rows.size,
          authenticated_resources: rows.count do |row|
            row[:authenticated_evidence]
          end,
          current_resources: rows.count do |row|
            row[:current_evidence]
          end,
          exact_resource_identities: rows.count do |row|
            row[:resource_identity_verified]
          end,
          positive_resource_states: rows.count do |row|
            row[:current_positive_state]
          end,
          non_positive_resource_states: rows.count do |row|
            row[:current_evidence] &&
              row[:resource_identity_verified] &&
              !row[:resource_state_verified]
          end,
          eligible_ci_activations: rows.count do |row|
            row[:eligible_for_activation_review]
          end,
          eligible_dependency_approvals: 0,
          automatic_activation_authorised: false
        },
        resources: rows,
        business_services: services
      }
    end

    private

    def assess(scope, observation)
      item = scope.cmdb_configuration_item

      row = {
        scope_id: scope.id,
        configuration_item_id: item.id,
        name: item.name,
        lifecycle_status: item.status,
        authenticated_evidence: false,
        provenance_verified: false,
        observation_id: nil,
        execution_id: nil,
        source_sha256: nil,
        current_evidence: false,
        resource_identity_verified: false,
        resource_state_verified: false,
        current_positive_state: false,
        operational_health_verified: false,
        eligible_for_activation_review: false,
        automatic_activation_authorised: false,
        classification: "EvidenceMissing",
        observed_at: nil,
        provider: nil,
        host: nil
      }

      return row unless observation

      execution = observation.cmdb_resource_evidence_execution
      reference = scope.cmdb_source_reference
      record = reference.source_record

      return row.merge(
        classification: "SourceRecordUnavailable"
      ) unless record

      binding = scope.enterprise_collector_target

      begin
        ResourceScopeGovernance.new(
          actor: @actor,
          roles: @roles
        ).verify_binding!(
          binding: binding,
          item: item,
          reference: reference
        )
      rescue ResourceScopeGovernance::ScopeError
        return row.merge(classification: "ScopeNoLongerValid")
      end

      return row.merge(
        classification: "EvidenceIntegrityFailure"
      ) unless Digest::SHA256.hexdigest(
        execution.raw_content
      ) == execution.source_sha256

      collector = execution.enterprise_monitoring_collector

      begin
        ResourceEvidenceEnvelope.verify_stored_signature!(
          content: execution.raw_content,
          signature: execution.signature,
          secret: ENV[collector.secret_env_key]
        )
      rescue ResourceEvidenceEnvelope::VerificationError => error
        classification =
          if error.message == "InvalidCollectorCredential"
            "EvidenceCredentialUnavailable"
          else
            "EvidenceSignatureInvalid"
          end

        return row.merge(classification: classification)
      end

      payload = JSON.parse(execution.raw_content)

      signed_rows = payload.fetch("observations").select do |entry|
        entry["source_reference_id"] == reference.id
      end

      consistent =
        payload["schema_version"] == ResourceEvidenceEnvelope::VERSION &&
        payload["purpose"] == ResourceEvidenceEnvelope::PURPOSE &&
        payload["collector_code"] == collector.code &&
        payload["platform"] == collector.platform &&
        payload["configuration_item_id"] ==
          binding.enterprise_monitoring_target.cmdb_configuration_item_id &&
        observation.cmdb_source_reference_id == reference.id &&
        observation.source_record_type == reference.source_record_type &&
        signed_rows.size == 1 &&
        signed_rows.first == observation.observation &&
        payload["execution_id"] == execution.execution_identifier &&
        payload["target_id"] == binding.enterprise_monitoring_target_id &&
        execution.enterprise_monitoring_collector_id ==
          binding.enterprise_monitoring_collector_id &&
        execution.enterprise_monitoring_target_id ==
          binding.enterprise_monitoring_target_id &&
        observation.cmdb_configuration_item_id == item.id &&
        observation.canonical_key == item.canonical_key &&
        observation.external_identifier == reference.external_identifier &&
        observation.observed_at == execution.observed_at &&
        Time.iso8601(payload.fetch("observed_at")).to_i ==
          execution.observed_at.to_i &&
        execution.observation_count ==
          execution.cmdb_resource_evidence_observations.count

      return row.merge(
        classification: "EvidenceIntegrityFailure"
      ) unless consistent

      data = observation.observation.fetch("data")
      provider = observation.observation.fetch("provider")
      host = record.infrastructure_asset.fqdn

      current =
        observation.observed_at <= @now &&
        @now - observation.observed_at <= 900

      identity_verified, state_verified =
        self.class.verify_provider(
          record: record,
          provider: provider,
          data: data,
          expected_host: host
        )

      classification =
        if !identity_verified
          "ProviderIdentityUnverified"
        elsif !current
          "AuthenticatedEvidenceStale"
        elsif state_verified
          "CurrentPositiveResourceState"
        else
          "CurrentNonPositiveResourceState"
        end

      row.merge(
        authenticated_evidence: true,
        provenance_verified: true,
        observation_id: observation.id,
        execution_id: execution.id,
        source_sha256: execution.source_sha256,
        current_evidence: current,
        resource_identity_verified: identity_verified,
        resource_state_verified: state_verified,
        current_positive_state: current &&
          identity_verified && state_verified,
        classification: classification,
        eligible_for_activation_review:
          item.status == "Unknown" &&
          current && identity_verified && state_verified,
        observed_at: observation.observed_at.iso8601,
        provider: provider,
        host: host
      )

    rescue JSON::ParserError, KeyError, TypeError, ArgumentError
      row.merge(classification: "EvidenceStructureInvalid")
    end

    def self.verify_provider(record:, provider:, data:, expected_host:)
      return [ false, false ] unless data.is_a?(Hash)

      normalize = ->(value) { value.to_s.strip.downcase }

      expected = normalize.call(expected_host)

      return [ false, false ] if expected.empty?

      return [ false, false ] unless
        normalize.call(data["actual_host"]) == expected &&
        data["authentication_method"] == "Kerberos" &&
        data["collection_status"] == "Successful"

      observed = data["provider_record"]

      return [ false, false ] unless observed.is_a?(Hash)

      case provider
      when "WindowsFeatures"
        return [ false, false ] unless
          record.class.name == "InfrastructureServiceInstance"

        name = normalize.call(record.metadata["name"])

        identity = name.present? &&
          name == normalize.call(observed["name"])

        [ identity, identity && observed["installed"] == true ]

      when "VirtualMachines"
        return [ false, false ] unless
          record.class.name == "InfrastructureTopologyResource" &&
          record.resource_type == "VirtualMachine"

        identifier = normalize.call(record.resource_key)

        identity = identifier.present? &&
          identifier == normalize.call(observed["id"])

        [
          identity,
          identity && normalize.call(observed["state"]) == "running"
        ]

      else
        [ false, false ]
      end
    end
  end
end
