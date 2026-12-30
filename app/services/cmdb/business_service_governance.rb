module Cmdb
  class BusinessServiceGovernance
    class GovernanceConflict < StandardError; end

    FIELDS = %w[
      name description business_owner technical_owner
      support_group criticality recovery_time_minutes
      recovery_point_minutes
    ].freeze

    TRANSITIONS = {
      "Planned" => %w[Active Inactive Retired],
      "Active" => %w[Inactive Retired],
      "Inactive" => %w[Active Retired],
      "Retired" => %w[Inactive]
    }.freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      authorize!
    end

    def update!(service_id:, attributes:, rationale:)
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)
      values = attributes.to_h.stringify_keys

      unless (values.keys - FIELDS).empty?
        raise ArgumentError,
              "Unsupported business service attributes"
      end

      service = CmdbBusinessService.find(service_id)

      service.with_lock do
        if service.status == "Retired"
          raise GovernanceConflict, "Retired business service"
        end

        before = snapshot(service)

        service.assign_attributes(values)

        if service.changed?
          ensure_activation_ready!(service) if service.status == "Active"

          service.save!

          record!(service, "ServiceUpdated", reason, before)
        end

        service
      end
    end

    def transition!(service_id:, status:, rationale:)
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)

      service = CmdbBusinessService.find(service_id)

      service.with_lock do
        target = status.to_s

        if service.status != target
          unless TRANSITIONS.fetch(service.status, []).include?(target)
            raise GovernanceConflict,
                  "Invalid business service transition"
          end

          before = snapshot(service)

          if target == "Active"
            begin
              LifecycleEnforcement.new(
                actor: @actor,
                roles: @roles
              ).verify_service_activation!(service: service)
            rescue LifecycleEnforcement::EnforcementError => error
              raise GovernanceConflict, error.message
            end
          end

          if target == "Retired" &&
             service.cmdb_service_dependencies.active.exists?

            raise GovernanceConflict,
                  "Active service dependencies block retirement"
          end

          service.update!(status: target)

          record!(
            service,
            "ServiceLifecycleChanged",
            reason,
            before
          )
        end

        service
      end
    end

    def self.activation_gaps(service)
      gaps = []

      gaps << "Business owner" if service.business_owner.blank?
      gaps << "Technical owner" if service.technical_owner.blank?
      gaps << "Support group" if service.support_group.blank?
      gaps << "Criticality" if service.criticality == "Unknown"
      gaps << "RTO" if service.recovery_time_minutes.nil?
      gaps << "RPO" if service.recovery_point_minutes.nil?

      approved = service.cmdb_service_dependencies.active
        .joins(:cmdb_configuration_item)
        .where(cmdb_configuration_items: { status: "Active" })
        .where(
          "cmdb_service_dependencies.metadata ->> 'review_state' = ?",
          "Approved"
        )

      gaps << "Approved active CI dependency" unless approved.exists?

      if service.cmdb_service_dependencies.where(
        status: "Inactive"
      ).exists?
        gaps << "Unresolved dependency review candidates"
      end

      invalid_active = service.cmdb_service_dependencies.active
        .joins(:cmdb_configuration_item)
        .where(
          "cmdb_configuration_items.status <> ? OR " \
          "COALESCE(cmdb_service_dependencies.metadata ->> 'review_state', '') <> ?",
          "Active",
          "Approved"
        )

      if invalid_active.exists?
        gaps << "Unapproved or inactive dependency endpoint"
      end


      required_unavailable = service.cmdb_service_dependencies.active
        .where(dependency_type: "Required")
        .joins(:cmdb_configuration_item)
        .where.not(cmdb_configuration_items: { status: "Active" })

      if required_unavailable.exists?
        gaps << "Required CI dependency not active"
      end

      gaps
    end

    private

    def authorize!
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def ensure_activation_ready!(service)
      gaps = self.class.activation_gaps(service)

      unless gaps.empty?
        raise GovernanceConflict,
              "Activation blocked: #{gaps.join(', ')}"
      end
    end

    def snapshot(service)
      service.attributes.slice(
        *(FIELDS + %w[status service_identifier])
      )
    end

    def record!(service, action, reason, before)
      GovernanceAudit.record!(
        actor: @actor,
        subject: service,
        action: action,
        rationale: reason,
        previous_values: before,
        new_values: snapshot(service)
      )
    end
  end
end
