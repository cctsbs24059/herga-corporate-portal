require "securerandom"

module Cmdb
  class CiGovernance
    class GovernanceConflict < StandardError; end

    TRANSITIONS = {
      "Planned" => %w[Active Inactive Retired],
      "Unknown" => %w[Active Inactive Retired],
      "Active" => %w[Inactive Retired],
      "Inactive" => %w[Active Retired],
      "Retired" => %w[Inactive]
    }.freeze

    GOVERNANCE_FIELDS = %w[
      owner support_group criticality environment
      location description
    ].freeze

    AUDIT_FIELDS = (
      GOVERNANCE_FIELDS +
      %w[
        ci_identifier canonical_key name status
        cmdb_ci_type_id management_source retired_at
      ]
    ).freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      authorize!
    end

    def register!(
      name:,
      classification:,
      rationale:,
      attributes: {}
    )
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)
      values = permitted_attributes!(attributes)

      type = CmdbCiType.active.find_by!(code: classification)

      identifier = SecureRandom.uuid

      ApplicationRecord.transaction do
        item = CmdbConfigurationItem.create!(
          values.merge(
            "cmdb_ci_type_id" => type.id,
            "ci_identifier" => "CI-MANUAL-#{identifier.upcase}",
            "canonical_key" => "manual:#{identifier}",
            "name" => name,
            "status" => "Planned",
            "management_source" => "Manual"
          )
        )

        record!(item, "Registered", reason, {})

        item
      end
    end

    def update!(ci_id:, attributes:, rationale:)
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)
      values = permitted_attributes!(attributes)

      item = CmdbConfigurationItem.find(ci_id)

      item.with_lock do
        raise GovernanceConflict, "Retired CI" if item.retired?

        before = snapshot(item)

        item.assign_attributes(values)

        if item.changed?
          item.save!

          event_type =
            if item.saved_change_to_owner? ||
               item.saved_change_to_support_group?

              "OwnershipChanged"

            elsif item.saved_change_to_criticality?
              "CriticalityChanged"
            else
              "Updated"
            end

          record!(item, event_type, reason, before)
        end

        item
      end
    end

    def transition!(ci_id:, status:, rationale:)
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)

      item = CmdbConfigurationItem.find(ci_id)

      item.with_lock do
        previous = item.status
        target = status.to_s

        if previous != target
          unless TRANSITIONS.fetch(previous, []).include?(target)
            raise GovernanceConflict,
                  "Invalid lifecycle transition"
          end

          before = snapshot(item)

          if target == "Active"
            begin
              LifecycleEnforcement.new(
                actor: @actor,
                roles: @roles
              ).verify_activation!(item: item)
            rescue LifecycleEnforcement::EnforcementError => error
              raise GovernanceConflict, error.message
            end
          end

          ensure_retirement_allowed!(item) if target == "Retired"

          if target != "Active"
            ensure_active_service_protection!(item)
          end

          item.update!(
            status: target,
            retired_at: target == "Retired" ? Time.current : nil
          )

          event_type =
            if previous == "Retired"
              "Restored"
            elsif target == "Retired"
              "Retired"
            elsif target == "Active"
              "Activated"
            else
              "Deactivated"
            end

          record!(item, event_type, reason, before)
        end

        item
      end
    end

    def reclassify!(ci_id:, classification:, rationale:)
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)

      item = CmdbConfigurationItem.find(ci_id)

      type = CmdbCiType.active.find_by!(code: classification)

      item.with_lock do
        raise GovernanceConflict, "Retired CI" if item.retired?

        if item.cmdb_ci_type_id != type.id
          before = snapshot(item)

          item.update!(cmdb_ci_type: type)

          record!(item, "ClassificationChanged", reason, before)
        end

        item
      end
    end

    private

    def authorize!
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def permitted_attributes!(attributes)
      values = attributes.to_h.stringify_keys

      unless (values.keys - GOVERNANCE_FIELDS).empty?
        raise ArgumentError, "Unsupported governance attributes"
      end

      values
    end

    def snapshot(item)
      item.attributes.slice(*AUDIT_FIELDS)
    end

    def ensure_retirement_allowed!(item)
      relationships = CmdbRelationship.active.where(
        source_ci_id: item.id
      ).or(
        CmdbRelationship.active.where(target_ci_id: item.id)
      )

      if relationships.exists?
        raise GovernanceConflict,
              "Active CI relationships block retirement"
      end

      if CmdbServiceDependency.active.where(
        cmdb_configuration_item_id: item.id
      ).exists?

        raise GovernanceConflict,
              "Active service dependencies block retirement"
      end
    end

    def ensure_active_service_protection!(item)
      dependencies = CmdbServiceDependency.active
        .joins(:cmdb_business_service)
        .where(cmdb_configuration_item_id: item.id)
        .where(cmdb_business_services: { status: "Active" })

      if dependencies.exists?
        raise GovernanceConflict,
              "Active business service dependencies block deactivation"
      end
    end

    def record!(item, event_type, reason, before)
      after = snapshot(item)

      GovernanceAudit.record!(
        actor: @actor,
        subject: item,
        action: event_type,
        rationale: reason,
        previous_values: before,
        new_values: after
      )

      CmdbLifecycleEvent.create!(
        cmdb_configuration_item: item,
        actor: @actor,
        event_type: event_type,
        previous_status: before["status"],
        new_status: item.status,
        occurred_at: Time.current,
        description: reason,
        details: {
          "previous_values" => before,
          "new_values" => after
        }
      )
    end
  end
end
