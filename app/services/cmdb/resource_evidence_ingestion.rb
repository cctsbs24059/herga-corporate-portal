module Cmdb
  class ResourceEvidenceIngestion
    MAXIMUM_OBSERVATIONS = 1000

    class SubmissionError < StandardError; end

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      @authorization = ResourceCollectorAuthorization.new(
        actor: actor,
        roles: roles
      )

      @scope_governance = ResourceScopeGovernance.new(
        actor: actor,
        roles: roles
      )
    end

    def submit!(
      collector_code:,
      target_id:,
      content:,
      signature:
    )
      ApplicationRecord.transaction(requires_new: true) do
        collector = EnterpriseMonitoringCollector.lock.find_by!(
          code: collector_code
        )

        target = EnterpriseMonitoringTarget.lock.find(
          target_id
        )

        authorization = @authorization.call(
          collector_code: collector_code,
          target_id: target.id
        )

        secret = ENV[collector.secret_env_key]

        now = Time.current

        envelope = ResourceEvidenceEnvelope.verify!(
          content: content,
          signature: signature,
          secret: secret,
          collector_code: collector.code,
          target_id: target.id,
          platform: collector.platform,
          configuration_item_id:
            authorization.fetch(:configuration_item_id),
          now: now
        )

        existing = CmdbResourceEvidenceExecution.find_by(
          enterprise_monitoring_collector_id: collector.id,
          execution_identifier: envelope.fetch(:execution_id)
        )

        if existing
          unless existing.source_sha256 ==
                 envelope.fetch(:source_sha256) &&
                 existing.enterprise_monitoring_target_id ==
                   target.id

            raise SubmissionError, "ConflictingExecutionReplay"
          end

          next receipt(existing, replayed: true)
        end

        observations = envelope.fetch(:observations)

        if observations.size > MAXIMUM_OBSERVATIONS
          raise SubmissionError, "ObservationLimitExceeded"
        end

        binding = EnterpriseCollectorTarget.lock.find_by!(
          enterprise_monitoring_collector_id: collector.id,
          enterprise_monitoring_target_id: target.id,
          active: true
        )

        prepared = observations.map do |observation|
          prepare_observation!(
            observation: observation,
            binding: binding
          )
        end

        reference_ids = prepared.map do |row|
          row.fetch(:cmdb_source_reference_id)
        end

        unless reference_ids.uniq.size == reference_ids.size
          raise SubmissionError, "DuplicateResourceObservation"
        end

        execution = CmdbResourceEvidenceExecution.create!(
          enterprise_monitoring_collector: collector,
          enterprise_monitoring_target: target,
          submitted_by: @actor,
          execution_identifier: envelope.fetch(:execution_id),
          source_sha256: envelope.fetch(:source_sha256),
          platform: collector.platform,
          schema_version: envelope.fetch(:schema_version),
          observed_at: envelope.fetch(:observed_at),
          received_at: now,
          observation_count: prepared.size,
          raw_content: content,
          signature: signature
        )

        prepared.each do |attributes|
          CmdbResourceEvidenceObservation.create!(
            attributes.merge(
              cmdb_resource_evidence_execution: execution,
              observed_at: envelope.fetch(:observed_at),
              verification_status:
                "AuthenticatedPendingVerification"
            )
          )
        end

        unless execution.cmdb_resource_evidence_observations.count ==
               prepared.size

          raise SubmissionError, "ObservationPersistenceMismatch"
        end

        receipt(execution, replayed: false)
      end
    end

    private

    def prepare_observation!(observation:, binding:)
      reference_id = observation["source_reference_id"]
      item_id = observation["configuration_item_id"]

      unless reference_id.is_a?(Integer) &&
             reference_id.positive? &&
             item_id.is_a?(Integer) &&
             item_id.positive?

        raise SubmissionError, "InvalidResourceIdentity"
      end

      scope = CmdbResourceCollectorScope.lock.find_by(
        enterprise_collector_target_id: binding.id,
        cmdb_source_reference_id: reference_id,
        cmdb_configuration_item_id: item_id,
        status: "Active"
      )

      unless scope
        raise SubmissionError, "DependentResourceNotAuthorised"
      end

      reference = CmdbSourceReference.lock.find(reference_id)
      item = CmdbConfigurationItem.lock.find(item_id)

      @scope_governance.verify_binding!(
        binding: binding,
        item: item,
        reference: reference
      )

      unless observation["canonical_key"] == item.canonical_key &&
             observation["external_identifier"].present? &&
             observation["external_identifier"] ==
               reference.external_identifier &&
             observation["source_record_type"] ==
               reference.source_record_type

        raise SubmissionError, "ResourceIdentityMismatch"
      end

      unless observation["provider"].is_a?(String) &&
             observation["provider"].present? &&
             observation["data"].is_a?(Hash)

        raise SubmissionError, "InvalidProviderObservation"
      end

      {
        cmdb_resource_collector_scope: scope,
        cmdb_configuration_item_id: item.id,
        cmdb_source_reference_id: reference.id,
        source_record_type: reference.source_record_type,
        external_identifier: reference.external_identifier,
        canonical_key: item.canonical_key,
        observation: observation
      }
    end

    def receipt(execution, replayed:)
      {
        execution_id: execution.id,
        execution_identifier: execution.execution_identifier,
        source_sha256: execution.source_sha256,
        observation_count: execution.observation_count,
        replayed: replayed,
        authenticated_submission: true,
        technical_lifecycle_verified: false,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end
  end
end
