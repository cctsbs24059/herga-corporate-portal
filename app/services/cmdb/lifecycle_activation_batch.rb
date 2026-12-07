require "digest"
require "json"

module Cmdb
  class LifecycleActivationBatch
    class ReviewConflict < StandardError; end

    MAXIMUM_BATCH_SIZE = 25

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def preview(configuration_item_ids:)
      authorize!

      ids = normalise_ids(configuration_item_ids)

      rows = MicrosoftLifecycleVerification.new(
        actor: @actor,
        roles: @roles
      ).call(configuration_item_ids: ids)

      unless rows.map { |row| row[:configuration_item_id] }.sort == ids
        raise ReviewConflict,
              "Batch includes unsupported or unmonitored configuration items"
      end

      {
        policy_version: LifecycleActivationPolicy::VERSION,
        configuration_item_ids: ids,
        items: rows,
        eligible: rows.all? { |row| row[:eligible] },
        review_digest: batch_digest(rows),
        automatic_activation_authorised: false
      }
    end

    def execute!(
      configuration_item_ids:,
      expected_review_digest:,
      rationale:,
      confirmation:
    )
      authorize!

      unless confirmation == "APPROVE CI ACTIVATION"
        raise ReviewConflict, "Explicit activation confirmation required"
      end

      reason = GovernanceAudit.validate_rationale!(rationale)
      ids = normalise_ids(configuration_item_ids)

      ApplicationRecord.transaction(isolation: :serializable) do
        items = CmdbConfigurationItem
          .where(id: ids)
          .order(:id)
          .lock
          .to_a

        unless items.map(&:id) == ids
          raise ReviewConflict, "Configuration item population changed"
        end

        reviewed = preview(configuration_item_ids: ids)

        unless reviewed[:review_digest] == expected_review_digest
          raise ReviewConflict, "Evidence changed; generate a new review"
        end

        unless reviewed[:eligible]
          raise ReviewConflict, "Batch contains ineligible configuration items"
        end

        governance = CiGovernance.new(
          actor: @actor,
          roles: @roles
        )

        items.each do |item|
          governance.transition!(
            ci_id: item.id,
            status: "Active",
            rationale: reason
          )
        end

        unless CmdbConfigurationItem.where(
          id: ids,
          status: "Active"
        ).count == ids.size
          raise ReviewConflict, "Lifecycle postcondition failed"
        end

        {
          activated_configuration_item_ids: ids,
          activated_count: ids.size,
          review_digest: expected_review_digest,
          dependency_approval_performed: false,
          business_service_activation_performed: false
        }
      end
    end

    private

    def authorize!
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      unless Array(@roles).map(&:to_s).include?("portal_admin")
        raise GovernanceAuthorization::AccessDenied,
              "Portal administrator required"
      end
    end

    def normalise_ids(values)
      ids = Array(values).map do |value|
        Integer(value.to_s, 10)
      end

      if ids.empty? ||
          ids.any? { |id| id <= 0 } ||
          ids.uniq.size != ids.size ||
          ids.size > MAXIMUM_BATCH_SIZE
        raise ArgumentError, "Invalid activation batch"
      end

      ids.sort
    end

    def batch_digest(rows)
      Digest::SHA256.hexdigest(
        JSON.generate(
          actor_id: @actor.id,
          policy_version: LifecycleActivationPolicy::VERSION,
          items: rows.map { |row| row[:review_digest] }
        )
      )
    end
  end
end
