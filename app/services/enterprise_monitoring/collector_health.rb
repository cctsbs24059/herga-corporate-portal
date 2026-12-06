module EnterpriseMonitoring
  class CollectorHealth
    def initialize(actor:, roles:, now: Time.current)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )

      @now = now
    end

    def call
      scopes = EnterpriseCollectorTarget
        .where(active: true)
        .includes(
          :enterprise_monitoring_collector,
          enterprise_monitoring_target: [
            :enterprise_monitoring_profile,
            :cmdb_configuration_item
          ]
        )

      records = scopes.filter_map do |scope|
        collector = scope.enterprise_monitoring_collector
        target = scope.enterprise_monitoring_target
        profile = target.enterprise_monitoring_profile

        next unless collector.active?
        next unless target.active? && profile.active?
        next unless profile.monitoring_type == "Telemetry"
        next unless Health.eligible_ci?(
          target.cmdb_configuration_item
        )

        execution = EnterpriseCollectionExecution.where(
          enterprise_monitoring_collector_id: collector.id,
          enterprise_monitoring_target_id: target.id
        ).order(received_at: :desc, id: :desc).first

        freshness = EvidenceFreshness.classify(
          observed_at: execution&.observed_at,
          maximum_age_seconds: profile.maximum_age_seconds,
          now: @now
        )

        {
          collector_id: collector.id,
          collector_code: collector.code,
          target_id: target.id,
          configuration_item_id:
            target.cmdb_configuration_item_id,
          configuration_item_name:
            target.cmdb_configuration_item.name,
          execution_id: execution&.execution_id,
          observed_at: execution&.observed_at,
          received_at: execution&.received_at,
          freshness: freshness,
          sample_count: execution&.sample_count,
          event_count: execution&.event_count
        }
      end

      counts = records.group_by do |record|
        record[:freshness]
      end.transform_values(&:size)

      {
        generated_at: @now,
        authorised_scopes: records.size,
        current_scopes: counts.fetch("Current", 0),
        stale_scopes: counts.fetch("Stale", 0),
        missing_scopes: counts.fetch("Missing", 0),
        future_dated_scopes: counts.fetch("FutureDated", 0),
        records: records
      }
    end
  end
end
