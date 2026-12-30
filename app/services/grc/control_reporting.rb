# frozen_string_literal: true

module Grc
  class ControlReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :grc_read
      )
    end

    def call(now: Time.current)
      active = GrcControl.active.where("next_review_at >= ?", now)

      current_ids = active.pluck(:id)

      approved = GrcRiskControl.approved

      covered_ids = approved.where(
        grc_control_id: current_ids
      ).distinct.pluck(:grc_risk_id)

      open_risks = GrcRisk.open

      {
        total_controls: GrcControl.count,
        active_controls: GrcControl.active.count,
        key_controls: GrcControl.where(key_control: true).count,
        suspended_controls: GrcControl.where(status: "Suspended").count,
        overdue_reviews: GrcControl.active.where(
          "next_review_at < ?", now
        ).count,
        pending_mappings: GrcRiskControl.where(status: "Proposed").count,
        open_risks: open_risks.count,
        covered_open_risks: open_risks.where(id: covered_ids).count,
        uncovered_open_risks: open_risks.where.not(id: covered_ids).count,
        unavailable_approved_mappings: approved.where.not(
          grc_control_id: current_ids
        ).count,
        status_distribution: GrcControl.group(:status).count,
        nature_distribution: GrcControl.group(:control_nature).count,
        execution_distribution: GrcControl.group(:execution_method).count
      }
    end
  end
end
