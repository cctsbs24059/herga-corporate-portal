module EnterpriseMonitoring
  class Management
    class WorkflowConflict < StandardError; end

    LOCK_KEY = 11_202_612_060

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register_profile!(code:, name:, monitoring_type:,
                          description:, maximum_age_seconds: 900)
      authorize!(:manage)

      locked do
        profile = EnterpriseMonitoringProfile.create!(
          code: code,
          name: name,
          monitoring_type: monitoring_type,
          description: description,
          maximum_age_seconds: maximum_age_seconds,
          registered_by: @actor,
          active: false
        )

        event!(profile, "ProfileRegistered", description)
        profile
      end
    end

    def activate!(profile_id:, rationale:)
      authorize!(:approve)

      locked do
        profile = EnterpriseMonitoringProfile.lock.find(profile_id)

        conflict!("Profile already active") if profile.active?

        conflict!("Independent approver required") if
          profile.registered_by_id == @actor.id

        profile.update!(
          active: true,
          approved_by: @actor,
          approved_at: Time.current
        )

        event!(profile, "ProfileActivated", rationale)
        profile
      end
    end

    def deactivate!(profile_id:, rationale:)
      authorize!(:approve)

      locked do
        profile = EnterpriseMonitoringProfile.lock.find(profile_id)
        conflict!("Profile already inactive") unless profile.active?

        profile.update!(active: false)

        event!(profile, "ProfileDeactivated", rationale)
        profile
      end
    end

    def authorise_target!(profile_id:, configuration_item_id:, rationale:)
      authorize!(:approve)

      locked do
        profile = EnterpriseMonitoringProfile.lock.find(profile_id)
        conflict!("Profile is inactive") unless profile.active?

        ci = CmdbConfigurationItem.lock.find(configuration_item_id)

        conflict!("Configuration item is ineligible") unless
          Health.eligible_ci?(ci) && Health.legacy_availability_eligible?(profile, ci)

        target = profile.enterprise_monitoring_targets.find_or_initialize_by(
          cmdb_configuration_item: ci
        )

        conflict!("Target already active") if target.persisted? && target.active?

        target.assign_attributes(
          active: true,
          authorised_by: @actor,
          rationale: rationale
        )

        target.save!

        event!(profile, "TargetAuthorised", rationale, target: target)
        target
      end
    end

    def revoke_target!(target_id:, rationale:)
      authorize!(:approve)

      locked do
        target = EnterpriseMonitoringTarget.lock.find(target_id)
        conflict!("Target already inactive") unless target.active?

        target.update!(active: false)

        event!(
          target.enterprise_monitoring_profile,
          "TargetRevoked", rationale, target: target
        )

        target
      end
    end

    def import_latest!(target_id:)
      authorize!(:manage)

      locked do
        target = EnterpriseMonitoringTarget.lock.find(target_id)
        profile = target.enterprise_monitoring_profile

        conflict!("Monitoring is disabled") unless
          target.active? && profile.active?

        conflict!("Configuration item is ineligible") unless
          Health.eligible_ci?(target.cmdb_configuration_item)

        references = CmdbSourceReference.where(
          cmdb_configuration_item_id: target.cmdb_configuration_item_id,
          source_system: "Infrastructure",
          source_record_type: "InfrastructureAsset",
          status: "Active"
        ).limit(2).to_a

        conflict!("Missing or ambiguous infrastructure mapping") unless
          references.one?

        asset = InfrastructureAsset.availability_eligible.find_by(
          id: references.first.source_record_id,
          status: "Active"
        )

        conflict!("Infrastructure asset is unavailable for monitoring") unless asset

        case profile.monitoring_type
        when "Connectivity"
          record = Infrastructure::AvailabilityPolicy.current_results(asset).order(checked_at: :desc, id: :desc).first

          conflict!("No connectivity evidence") unless record

          observed_at = record.checked_at
          status = Health.connectivity_status(record)

          evidence = record.attributes.slice(
            "infrastructure_asset_id",
            "dns_status",
            "icmp_status",
            "icmp_response_ms"
          )

        when "Availability"
          assessments = InfrastructureAvailabilityAssessment.where(infrastructure_asset_id: asset.id)
          if asset.availability_policy_changed_at
            assessments = assessments.where("period_end > ?", asset.availability_policy_changed_at)
          end
          record = assessments.order(period_end: :desc, id: :desc).first

          conflict!("No availability evidence") unless record

          observed_at = record.period_end
          status = Health.availability_status(record)

          evidence = record.attributes.slice(
            "infrastructure_asset_id",
            "assessment_status",
            "availability_percentage",
            "threshold_percentage",
            "total_checks",
            "unknown_checks"
          )

        else
          conflict!("Collector not implemented for this monitoring type")
        end

        conflict!("Future evidence rejected") if
          observed_at.blank? || observed_at > Time.current

        existing = target.enterprise_monitoring_observations.find_by(
          source_system: record.class.name,
          source_record_id: record.id
        )

        next existing if existing

        observation = target.enterprise_monitoring_observations.create!(
          source_system: record.class.name,
          source_record_id: record.id,
          health_status: status,
          observed_at: observed_at,
          evidence: evidence
        )

        event!(
          profile,
          "ObservationImported",
          "Historical monitoring evidence imported",
          target: target,
          details: {
            observation_id: observation.id,
            source_record_id: record.id
          }
        )

        observation
      end
    end

    private

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: permission
      )
    end

    def locked
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{LOCK_KEY})"
        )

        yield
      end
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def event!(profile, action, rationale, target: nil, details: {})
      EnterpriseMonitoringEvent.create!(
        enterprise_monitoring_profile: profile,
        enterprise_monitoring_target: target,
        actor: @actor,
        action: action,
        rationale: rationale,
        details: details,
        occurred_at: Time.current
      )
    end
  end
end
