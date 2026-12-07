module Cmdb
  class DependencyGovernance
    class GovernanceConflict < StandardError; end

    TYPES = %w[
      Required Optional Redundant Supporting
    ].freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      authorize!
    end

    def decide!(
      dependency_id:,
      decision:,
      rationale:,
      dependency_type: nil
    )
      authorize!

      reason = GovernanceAudit.validate_rationale!(rationale)

      decision = decision.to_s

      unless %w[Approve Reject Retire].include?(decision)
        raise ArgumentError, "Invalid dependency decision"
      end

      dependency = CmdbServiceDependency.find(dependency_id)

      service = dependency.cmdb_business_service

      service.with_lock do
        dependency.with_lock do
          item = dependency.cmdb_configuration_item

          item.with_lock do
            before = snapshot(dependency)

            case decision
            when "Approve"
              unless dependency.status == "Inactive"
                raise GovernanceConflict,
                      "Only inactive dependencies may be approved"
              end

              unless TYPES.include?(dependency_type.to_s)
                raise ArgumentError,
                      "Invalid dependency classification"
              end

              if item.retired? || service.status == "Retired"
                raise GovernanceConflict,
                      "Retired dependency endpoint"
              end

              begin
                LifecycleEnforcement.new(
                  actor: @actor,
                  roles: @roles
                ).verify_dependency!(
                  item: item,
                  service: service
                )
              rescue LifecycleEnforcement::EnforcementError => error
                raise GovernanceConflict, error.message
              end

              dependency.assign_attributes(
                status: "Active",
                dependency_type: dependency_type.to_s
              )

              review_state = "Approved"

            when "Reject"
              unless dependency.status == "Inactive"
                raise GovernanceConflict,
                      "Only inactive candidates may be rejected"
              end

              dependency.status = "Retired"
              review_state = "Rejected"

            when "Retire"
              unless dependency.status == "Active"
                raise GovernanceConflict,
                      "Only active dependencies may be retired"
              end

              if service.status == "Active"
                raise GovernanceConflict,
                      "Deactivate business service before dependency retirement"
              end

              dependency.status = "Retired"
              review_state = "Retired"
            end

            dependency.metadata = dependency.metadata.merge(
              "review_state" => review_state,
              "reviewed_by_user_id" => @actor.id,
              "reviewed_at" => Time.current.iso8601,
              "review_rationale" => reason,
              "automatically_approved" => false
            )

            dependency.save!

            GovernanceAudit.record!(
              actor: @actor,
              subject: dependency,
              action: "Dependency#{decision}",
              rationale: reason,
              previous_values: before,
              new_values: snapshot(dependency)
            )

            dependency
          end
        end
      end
    end

    private

    def authorize!
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def snapshot(dependency)
      dependency.attributes.slice(
        "status",
        "dependency_type",
        "cmdb_business_service_id",
        "cmdb_configuration_item_id"
      ).merge(
        "review_state" => dependency.metadata["review_state"]
      )
    end
  end
end
