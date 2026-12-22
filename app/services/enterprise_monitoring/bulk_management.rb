module EnterpriseMonitoring
  class BulkManagement
    MAX_TARGETS = 500

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )

      @management = Management.new(actor: actor, roles: roles)
    end

    def preview(profile_id:)
      profile = EnterpriseMonitoringProfile.find(profile_id)

      raise Management::WorkflowConflict,
        "Profile must be active" unless profile.active?

      unless %w[Connectivity Availability].include?(profile.monitoring_type)
        raise Management::WorkflowConflict,
          "Bulk infrastructure onboarding requires a legacy evidence profile"
      end

      references = CmdbSourceReference.where(
        source_system: "Infrastructure",
        source_record_type: "InfrastructureAsset",
        status: "Active"
      ).includes(:cmdb_configuration_item).to_a

      grouped = references.group_by(&:cmdb_configuration_item_id)

      asset_ids = InfrastructureAsset.availability_eligible.where(
        id: references.map(&:source_record_id),
        status: "Active"
      ).pluck(:id).to_set

      existing = profile.enterprise_monitoring_targets.active
        .pluck(:cmdb_configuration_item_id).to_set

      grouped.filter_map do |ci_id, matches|
        next unless matches.one?

        reference = matches.first
        ci = reference.cmdb_configuration_item

        next unless Health.eligible_ci?(ci)
        next unless asset_ids.include?(reference.source_record_id)
        next if existing.include?(ci_id)

        {
          configuration_item_id: ci.id,
          name: ci.name,
          fqdn: ci.fqdn,
          infrastructure_asset_id: reference.source_record_id
        }
      end.sort_by { |item| item[:configuration_item_id] }
    end

    def authorise!(profile_id:, configuration_item_ids:, rationale:)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: :approve
      )

      ids = Array(configuration_item_ids).map do |value|
        Integer(value.to_s, 10)
      end.uniq

      raise Management::WorkflowConflict,
        "Invalid target population" if ids.empty? ||
          ids.size > MAX_TARGETS || ids.any? { |id| id <= 0 }

      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        eligible = preview(profile_id: profile_id)
          .map { |item| item[:configuration_item_id] }

        raise Management::WorkflowConflict,
          "Selection contains ineligible targets" unless
            (ids - eligible).empty?

        ids.map do |id|
          @management.authorise_target!(
            profile_id: profile_id,
            configuration_item_id: id,
            rationale: rationale
          )
        end
      end
    end

    def synchronise!(profile_id:)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: :manage
      )

      profile = EnterpriseMonitoringProfile.find(profile_id)

      raise Management::WorkflowConflict,
        "Profile inactive" unless profile.active?

      raise Management::WorkflowConflict,
        "Unsupported historical source" unless
          %w[Connectivity Availability].include?(profile.monitoring_type)

      result = {
        processed: 0,
        successful: 0,
        failed: 0,
        failures: []
      }

      profile.enterprise_monitoring_targets.active.find_each do |target|
        result[:processed] += 1

        begin
          @management.import_latest!(target_id: target.id)
          result[:successful] += 1
        rescue Management::WorkflowConflict,
               ActiveRecord::RecordInvalid => error
          result[:failed] += 1

          if result[:failures].size < 100
            result[:failures] << {
              target_id: target.id,
              reason: error.message
            }
          end
        end
      end

      result
    end
  end
end
