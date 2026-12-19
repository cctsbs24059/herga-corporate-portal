
# frozen_string_literal: true

module Infrastructure
  class NotificationReconciler
    def call(now: Time.current)
      unless NotificationSettings.enabled?
        return {
          enabled: false,
          created: 0,
          recovered: 0
        }
      end

      cutoff = NotificationSettings.activation_time

      return {
        enabled: false,
        created: 0,
        recovered: 0
      } if cutoff.nil? || now < cutoff

      # Recover interrupted delivery attempts.
      recovery = NotificationRecovery.new.call(now: now)

      AvailabilityNotificationPolicy.sweep_pending!
      created = 0

      # --------------------------------------------------------
      # Incident opened
      # --------------------------------------------------------

      InfrastructureIncident
        .where(first_detected_at: cutoff..now)
        .find_each do |incident|

        created += emit(
          "IncidentOpened",
          incident,
          incident.first_detected_at
        )
      end

      # --------------------------------------------------------
      # Incident recovered
      # --------------------------------------------------------

      InfrastructureIncident
        .where(
          resolved_at: cutoff..now,
          status: "Resolved"
        )
        .find_each do |incident|

        created += emit(
          "IncidentRecovered",
          incident,
          incident.resolved_at
        )
      end

      # --------------------------------------------------------
      # Availability threshold breached
      # --------------------------------------------------------

      InfrastructureAvailabilityAlert
        .where(first_detected_at: cutoff..now)
        .find_each do |alert|

        created += emit(
          "AvailabilityBreached",
          alert,
          alert.first_detected_at
        )
      end

      # --------------------------------------------------------
      # Availability recovered
      # --------------------------------------------------------

      InfrastructureAvailabilityAlert
        .where(
          cleared_at: cutoff..now,
          status: "Cleared"
        )
        .find_each do |alert|

        created += emit(
          "AvailabilityRecovered",
          alert,
          alert.cleared_at
        )
      end

      # --------------------------------------------------------
      # Critical incident escalation
      # --------------------------------------------------------

      eligible_at =
        now - NotificationSettings.escalation_minutes.minutes

      if eligible_at >= cutoff
        InfrastructureIncident
          .where(
            status: %w[Open Acknowledged],
            severity: "Critical"
          )
          .where(first_detected_at: cutoff..eligible_at)
          .find_each do |incident|

          created += emit(
            "CriticalEscalation",
            incident,
            incident.first_detected_at
          )
        end
      end

      {
        enabled: true,
        created: created,
        recovered: recovery[:recovered]
      }
    end

    private

    def emit(event_type, source, occurred_at)
      return 0 unless occurred_at

      key = [
        source.class.name,
        source.id,
        event_type,
        NotificationSettings::RECIPIENT.downcase
      ].join(":")

      # Existing events must not be recreated or modified.
      return 0 if InfrastructureNotification.exists?(event_key: key)

      begin
        asset = AvailabilityNotificationPolicy.asset_for(source)
        InfrastructureNotification.transaction(requires_new: true) do
          asset&.lock!
          suppression = AvailabilityNotificationPolicy.reason(asset, occurred_at)
          InfrastructureNotification.create!(
            event_key: key,
            source_type: source.class.name,
            source_id: source.id,
            event_type: event_type,
            recipient: NotificationSettings::RECIPIENT,
            occurred_at: occurred_at,
            status: suppression ? "Suppressed" : "Pending",
            policy_suppressed_at: suppression ? Time.current : nil,
            policy_suppression_reason: suppression
          )
        end

        1
      rescue ActiveRecord::RecordNotUnique
        # A concurrent execution may have inserted the same event.
        raise unless InfrastructureNotification.exists?(event_key: key)

        0
      rescue ActiveRecord::RecordInvalid => error
        # Model-level uniqueness validation may detect a concurrent
        # insertion before the database unique index is reached.
        record = error.record

        duplicate_event_key =
          record.is_a?(InfrastructureNotification) &&
          record.event_key == key &&
          record.errors.attribute_names == [:event_key] &&
          record.errors.details[:event_key].present? &&
          record.errors.details[:event_key].all? do |detail|
            detail[:error] == :taken
          end

        raise unless duplicate_event_key
        raise unless InfrastructureNotification.exists?(event_key: key)

        0
      end
    end
  end
end
