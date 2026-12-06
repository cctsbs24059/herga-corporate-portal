module EnterpriseMonitoring
  class CollectorManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorise!(:read)
    end

    def register!(code:, name:, platform:, secret_env_key:)
      authorise!(:approve)

      transaction do
        collector = EnterpriseMonitoringCollector.create!(
          code: code.to_s.strip.upcase,
          name: name,
          platform: platform,
          secret_env_key: secret_env_key,
          registered_by: @actor,
          active: false
        )

        collector
      end
    end

    def activate!(id:)
      authorise!(:approve)

      transaction do
        collector = EnterpriseMonitoringCollector.lock.find(id)

        conflict!("Independent collector approval required") if
          collector.registered_by_id == @actor.id

        conflict!("Collector secret unavailable") unless
          ENV[collector.secret_env_key].to_s.bytesize >= 32

        collector.update!(
          active: true,
          approved_by: @actor,
          approved_at: Time.current
        )

        collector
      end
    end

    def deactivate!(id:)
      authorise!(:approve)

      transaction do
        collector = EnterpriseMonitoringCollector.lock.find(id)
        collector.update!(active: false)
        collector
      end
    end

    def authorise_target!(collector_id:, target_id:, rationale:)
      authorise!(:approve)

      transaction do
        collector = EnterpriseMonitoringCollector.lock.find(collector_id)
        target = EnterpriseMonitoringTarget.lock.find(target_id)

        conflict!("Collector inactive") unless collector.active?

        conflict!("Target not eligible for telemetry") unless
          target.active? &&
          target.enterprise_monitoring_profile.active? &&
          target.enterprise_monitoring_profile.monitoring_type == "Telemetry" &&
          Health.eligible_ci?(target.cmdb_configuration_item)

        scope = EnterpriseCollectorTarget.find_or_initialize_by(
          enterprise_monitoring_collector: collector,
          enterprise_monitoring_target: target
        )

        conflict!("Target already authorised") if
          scope.persisted? && scope.active?

        scope.assign_attributes(
          active: true,
          authorised_by: @actor,
          rationale: rationale
        )

        scope.save!
        scope
      end
    end

    def revoke_target!(id:, rationale:)
      authorise!(:approve)

      transaction do
        scope = EnterpriseCollectorTarget.lock.find(id)

        scope.update!(
          active: false,
          authorised_by: @actor,
          rationale: rationale
        )

        scope
      end
    end

    private

    def authorise!(permission)
      Authorization.authorize!(
        actor: @actor, roles: @roles, permission: permission
      )
    end

    def transaction(&block)
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Management::LOCK_KEY})"
        )

        block.call
      end
    end

    def conflict!(message)
      raise Management::WorkflowConflict, message
    end
  end
end
