module EnterpriseMonitoring
  class MaintenanceAwareness
    ELIGIBLE_STATUSES = %w[Authorised Scheduled Implementing].freeze

    def initialize(now: Time.current)
      @now = now
    end

    def call(configuration_item_id:)
      changes = ChangeRequest
        .joins(:change_configuration_items)
        .where(
          change_configuration_items: {
            cmdb_configuration_item_id: configuration_item_id
          }
        )
        .where(status: ELIGIBLE_STATUSES)
        .where.not(approved_by_id: nil)
        .where.not(approved_at: nil)
        .where("approved_by_id <> requested_by_id")
        .where("approved_at <= ?", @now)
        .where("planned_start_at <= ?", @now)
        .where("planned_end_at > ?", @now)
        .includes(:change_maintenance_window)
        .distinct

      blackout = ChangeMaintenanceWindow
        .where(window_type: "Blackout")
        .where("starts_at <= ? AND ends_at > ?", @now, @now)
        .exists?

      eligible = changes.select do |change|
        window = change.change_maintenance_window

        window.present? &&
          window.window_type == "Maintenance" &&
          window.starts_at <= change.planned_start_at &&
          window.ends_at >= change.planned_end_at &&
          window.starts_at <= @now &&
          window.ends_at > @now
      end

      {
        configuration_item_id: configuration_item_id,
        maintenance_active: eligible.any? && !blackout,
        blackout_active: blackout,
        change_request_ids: eligible.map(&:id),
        assessed_at: @now
      }
    end
  end
end
