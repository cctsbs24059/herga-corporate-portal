# frozen_string_literal: true

module Infrastructure
  module AvailabilityNotificationPolicy
    def self.source_for(notification)
      case notification.source_type
      when "InfrastructureIncident"
        InfrastructureIncident.find_by(id: notification.source_id)
      when "InfrastructureAvailabilityAlert"
        InfrastructureAvailabilityAlert.find_by(id: notification.source_id)
      end
    end

    def self.asset_for(source)
      case source
      when InfrastructureIncident
        source.infrastructure_asset if source.incident_type == InfrastructureIncident::TYPE_ICMP
      when InfrastructureAvailabilityAlert
        source.infrastructure_asset
      end
    end

    def self.reason(asset, occurred_at)
      return nil unless asset
      return asset.availability_monitoring_reason unless asset.availability_monitoring_eligible?
      if occurred_at && asset.availability_policy_changed_at &&
         occurred_at < asset.availability_policy_changed_at
        return "Event predates current availability monitoring eligibility"
      end
      nil
    end

    # Only Pending notifications which have not been claimed may be suppressed.
    # Preserve Sending, Accepted and Unknown, including their delivery evidence.
    def self.suppress_pending!(notification, reason)
      now = Time.current
      InfrastructureNotification.where(id: notification.id, status: "Pending").update_all(
        status: "Suppressed", policy_suppressed_at: now,
        policy_suppression_reason: reason, updated_at: now
      )
    end

    def self.sweep_pending!
      InfrastructureNotification.where(status: "Pending", source_type: [
        "InfrastructureIncident", "InfrastructureAvailabilityAlert"
      ]).find_each do |notification|
        asset = asset_for(source_for(notification))
        next unless asset

        asset.with_lock do
          suppression = reason(asset, notification.occurred_at)
          suppress_pending!(notification, suppression) if suppression
        end
      end
    end
  end
end
