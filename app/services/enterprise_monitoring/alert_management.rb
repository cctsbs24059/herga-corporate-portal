module EnterpriseMonitoring
  class AlertManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorise!(:read)
    end

    def register_rule!(target_id:, **attributes)
      authorise!(:approve)

      allowed = %i[
        name platform metric_name dimension operator threshold
        consecutive_breaches consecutive_recoveries
        maximum_age_seconds severity
      ]

      conflict!("Unsupported rule attributes") unless
        (attributes.keys - allowed).empty?

      transaction do
        target = EnterpriseMonitoringTarget.find(target_id)

        conflict!("Ineligible telemetry target") unless eligible?(target)

        EnterpriseAlertRule.create!(
          attributes.merge(
            enterprise_monitoring_target: target,
            registered_by: @actor,
            active: false
          )
        )
      end
    end

    def activate_rule!(id:)
      authorise!(:approve)

      transaction do
        rule = EnterpriseAlertRule.lock.find(id)

        conflict!("Independent rule approval required") if
          rule.registered_by_id == @actor.id

        conflict!("Ineligible telemetry target") unless
          eligible?(rule.enterprise_monitoring_target)

        rule.update!(
          active: true,
          approved_by: @actor,
          approved_at: Time.current
        )

        rule
      end
    end

    def evaluate!(rule_id:, now: Time.current)
      authorise!(:manage)

      conflict!("Future evaluation time") if now > Time.current

      transaction do
        rule = EnterpriseAlertRule.lock.find(rule_id)

        next :disabled unless rule.active? &&
          eligible?(rule.enterprise_monitoring_target)

        target = rule.enterprise_monitoring_target

        # Only samples backed by authenticated executions are eligible.
        execution_scope = EnterpriseCollectionExecution.where(
          enterprise_monitoring_target: target
        )

        samples = EnterpriseTelemetrySample.where(
          enterprise_monitoring_target: target,
          platform: rule.platform,
          metric_name: rule.metric_name,
          dimension: rule.dimension
        ).where(
          observed_at: (now - rule.maximum_age_seconds.seconds)..now
        ).where(
          source_sha256: execution_scope.select(:source_sha256)
        ).order(observed_at: :desc, id: :desc)

        required = [
          rule.consecutive_breaches,
          rule.consecutive_recoveries
        ].max

        # Multiple submissions with identical observation timestamps
        # must not inflate consecutive-breach counts.
        latest = samples.limit(1000).to_a
          .uniq(&:observed_at).first(required)

        next :insufficient_evidence if latest.empty?

        current = rule.enterprise_monitoring_alerts.open.first

        newest = latest.first

        if current && newest.observed_at <= current.last_observed_at
          next :unchanged
        end

        breaches = latest.first(rule.consecutive_breaches)

        recoveries = latest.first(rule.consecutive_recoveries)

        breach_confirmed =
          breaches.size == rule.consecutive_breaches &&
          breaches.all? { |sample| rule.breached?(sample.metric_value) }

        recovery_confirmed =
          recoveries.size == rule.consecutive_recoveries &&
          recoveries.all? { |sample| !rule.breached?(sample.metric_value) }

        if current
          if recovery_confirmed &&
             recoveries.all? { |sample|
               sample.observed_at > current.first_detected_at
             }

            current.update!(
              status: "Resolved",
              last_value: newest.metric_value,
              last_observed_at: newest.observed_at,
              resolved_at: now
            )

            audit!(rule, "AlertResolved", current)
            next :resolved
          end

          current.update!(
            last_value: newest.metric_value,
            last_observed_at: newest.observed_at
          )

          next :updated
        end

        next :normal unless breach_confirmed

        previous = rule.enterprise_monitoring_alerts
          .where(status: "Resolved")
          .order(last_observed_at: :desc).first

        if previous && breaches.any? { |sample|
             sample.observed_at <= previous.last_observed_at
           }

          next :unchanged
        end

        alert = EnterpriseMonitoringAlert.create!(
          enterprise_alert_rule: rule,
          status: "Active",
          severity: rule.severity,
          last_value: newest.metric_value,
          first_detected_at: now,
          last_observed_at: newest.observed_at
        )

        audit!(rule, "AlertRaised", alert)
        :raised
      end
    end

    def acknowledge!(id:, rationale:)
      authorise!(:manage)

      conflict!("Acknowledgement rationale required") unless
        rationale.to_s.strip.length.between?(10, 20000)

      transaction do
        alert = EnterpriseMonitoringAlert.lock.find(id)

        conflict!("Alert is not active") unless alert.status == "Active"

        alert.update!(
          status: "Acknowledged",
          acknowledged_by: @actor,
          acknowledged_at: Time.current,
          acknowledgement: rationale
        )

        audit!(
          alert.enterprise_alert_rule,
          "AlertAcknowledged",
          alert
        )

        alert
      end
    end

    private

    def eligible?(target)
      target.active? &&
        target.enterprise_monitoring_profile.active? &&
        target.enterprise_monitoring_profile.monitoring_type == "Telemetry" &&
        Health.eligible_ci?(target.cmdb_configuration_item)
    end

    def audit!(rule, action, alert)
      target = rule.enterprise_monitoring_target

      EnterpriseMonitoringEvent.create!(
        enterprise_monitoring_profile: target.enterprise_monitoring_profile,
        enterprise_monitoring_target: target,
        actor: @actor,
        action: action,
        rationale: "Enterprise threshold alert lifecycle",
        occurred_at: Time.current,
        details: {
          rule_id: rule.id,
          alert_id: alert.id,
          status: alert.status,
          last_value: alert.last_value.to_s("F")
        }
      )
    end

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
