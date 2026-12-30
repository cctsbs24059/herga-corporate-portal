require "json"
require "digest"
require "time"

module Cmdb
  class ResourceLifecycleReview
    class ReviewError < StandardError; end

    POLICY_VERSION = "1.1".freeze

    MAXIMUM_BATCH_SIZE = 100

    def initialize(actor:, roles:, now: Time.current)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise ReviewError, "Portal administrator required"
      end

      @actor = actor
      @roles = roles
      @now = now
    end

    def call(configuration_item_ids: nil)
      scopes = CmdbResourceCollectorScope.active

      if configuration_item_ids
        ids = Array(configuration_item_ids)

        unless ids.any? &&
               ids.size <= MAXIMUM_BATCH_SIZE &&
               ids.all? { |id| id.is_a?(Integer) && id.positive? } &&
               ids.uniq.size == ids.size
          raise ReviewError, "Invalid configuration item selection"
        end

        scopes = scopes.where(cmdb_configuration_item_id: ids)
      end

      grouped = scopes.order(:id).to_a.group_by(
        &:cmdb_configuration_item_id
      )

      if configuration_item_ids &&
         grouped.keys.sort != configuration_item_ids.sort
        raise ReviewError, "Selection contains unscoped resources"
      end

      assurance = Cmdb::AuthenticatedResourceAssurance.new(
        actor: @actor,
        roles: @roles,
        now: @now
      ).call

      assurance_rows = assurance.fetch(:resources).group_by do |row|
        row.fetch(:scope_id)
      end

      rows = grouped.map do |item_id, item_scopes|
        item = CmdbConfigurationItem.find(item_id)

        review_item(item, item_scopes, assurance_rows)
      end

      rows.sort_by! { |row| row.fetch(:configuration_item_id) }

      digest_material = {
        policy_version: POLICY_VERSION,
        actor_id: @actor.id,
        resources: rows.map do |row|
          [
            row.fetch(:configuration_item_id),
            row.fetch(:review_digest)
          ]
        end
      }

      {
        policy_version: POLICY_VERSION,
        generated_at: @now.iso8601,
        summary: {
          resources_assessed: rows.size,
          eligible_for_review: rows.count do |row|
            row.fetch(:eligible_for_administrative_review)
          end,
          blocked_resources: rows.count do |row|
            !row.fetch(:eligible_for_administrative_review)
          end,
          automatic_activation_authorised: false,
          automatic_dependency_approval_authorised: false
        },
        review_digest: Digest::SHA256.hexdigest(
          JSON.generate(digest_material)
        ),
        resources: rows
      }
    end

    private

    def review_item(item, scopes, assurance_rows)
      observations = scopes.map do |scope|
        matches = assurance_rows.fetch(scope.id, [])

        verified = matches.size == 1 ? matches.first : nil

        review_scope(item, scope, verified)
      end

      blockers = observations.flat_map do |row|
        row.fetch(:blockers)
      end.uniq.sort

      eligible = observations.any? && blockers.empty?

      material = {
        configuration_item_id: item.id,
        lifecycle_status: item.status,
        item_updated_at: item.updated_at.iso8601(6),
        observations: observations,
        eligible: eligible
      }

      {
        configuration_item_id: item.id,
        name: item.name,
        lifecycle_status: item.status,
        observations: observations,
        blockers: blockers,
        eligible_for_administrative_review: eligible,
        proposed_status: eligible ? "Active" : nil,
        administrative_approval_required: true,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false,
        operational_health_verified: false,
        review_digest: Digest::SHA256.hexdigest(
          JSON.generate(material)
        )
      }
    end

    def review_scope(item, scope, verified)
      reference = CmdbSourceReference.find(
        scope.cmdb_source_reference_id
      )

      source = Cmdb::SourceIdentityVerification.new.call(
        configuration_item: item,
        reference: reference
      )

      source_verified =
        source.fetch(:source_identity_verified) == true

      binding = EnterpriseCollectorTarget.find(
        scope.enterprise_collector_target_id
      )

      binding_verified = false

      begin
        Cmdb::ResourceScopeGovernance.new(
          actor: @actor,
          roles: @roles
        ).verify_binding!(
          binding: binding,
          item: item,
          reference: reference
        )

        binding_verified = true
      rescue Cmdb::ResourceScopeGovernance::ScopeError
        binding_verified = false
      end

      observation = CmdbResourceEvidenceObservation
        .where(cmdb_resource_collector_scope_id: scope.id)
        .order(observed_at: :desc, id: :desc)
        .first

      execution = observation&.cmdb_resource_evidence_execution

      # Trust only the authenticated assurance result for
      # the exact current scope, observation and execution.
      # Missing or mismatched evidence remains fail closed.

      matching_evidence =
        verified.is_a?(Hash) &&
        observation.present? &&
        execution.present? &&
        verified[:scope_id] == scope.id &&
        verified[:configuration_item_id] == item.id &&
        verified[:lifecycle_status] == item.status &&
        verified[:observation_id] == observation.id &&
        verified[:execution_id] == execution.id &&
        verified[:source_sha256] == execution.source_sha256 &&
        verified[:authenticated_evidence] == true &&
        verified[:provenance_verified] == true

      identity_verified =
        matching_evidence &&
        verified[:resource_identity_verified] == true

      evidence = {
        authenticated_evidence: matching_evidence == true,
        provenance_verified: matching_evidence == true,
        resource_identity_verified: identity_verified == true,
        collection_successful: identity_verified == true,
        resource_state_verified:
          identity_verified &&
          verified[:resource_state_verified] == true,
        conflicting_evidence:
          identity_verified ? false : nil,
        observed_at: observation&.observed_at,
        source_sha256: execution&.source_sha256
      }

      policy = Cmdb::AuthenticatedResourceLifecyclePolicy.assess(
        lifecycle_status: item.status,
        evidence: evidence,
        scope_active: scope.status == "Active" && binding_verified,
        source_identity_verified: source_verified,
        now: @now
      )

      blockers = policy.fetch(:blockers).dup

      unless matching_evidence &&
             verified[:eligible_for_activation_review] == true
        blockers << "AuthenticatedAssuranceNotEligible"
      end

      blockers = blockers.uniq.sort

      {
        resource_scope_id: scope.id,
        source_reference_id: reference.id,
        scope_updated_at: scope.updated_at.iso8601(6),
        source_reference_updated_at: reference.updated_at.iso8601(6),
        binding_verified: binding_verified,
        source_identity_verified: source_verified,
        observation_id: observation&.id,
        execution_id: execution&.id,
        source_sha256: execution&.source_sha256,
        observed_at: observation&.observed_at&.iso8601(6),
        authenticated_evidence: matching_evidence == true,
        evidence_classification:
          verified&.fetch(:classification, nil),
        eligible_for_administrative_review:
          blockers.empty?,
        blockers: blockers
      }
    end
  end
end
