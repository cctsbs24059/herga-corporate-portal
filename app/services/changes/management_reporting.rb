require "csv"

module Changes
  class ManagementReporting
    PERIODS = [ 7, 30, 90, 365 ].freeze

    def initialize(actor:, roles:)
      Changes::Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :change_read
      )
    end

    def call(days: 30, now: Time.current)
      days = days.to_i
      days = 30 unless PERIODS.include?(days)

      start_at = now - days.days
      period = start_at..now

      changes = ChangeRequest.where(created_at: period)
      releases = EnterpriseRelease.where(created_at: period)

      change_counts = changes.group(:status).count
      release_counts = releases.group(:status).count

      change_outcomes = %w[Implemented Failed RolledBack].sum do |status|
        change_counts.fetch(status, 0)
      end

      release_outcomes = %w[Deployed Failed RolledBack].sum do |status|
        release_counts.fetch(status, 0)
      end

      approvals = ChangeApprovalDecision.where(decided_at: period)
      reviews = EnterpriseImplementationReview.where(reviewed_at: period)
      closures = EnterpriseGovernanceClosure.where(closed_at: period)

      lead_time = ChangeRequest
        .where(approved_at: period)
        .where.not(submitted_at: nil)
        .where("approved_at >= submitted_at")
        .average(
          Arel.sql("EXTRACT(EPOCH FROM (approved_at - submitted_at)) / 3600.0")
        )

      release_schedule = EnterpriseRelease
        .where(deployment_completed_at: period)
        .where(status: "Deployed")
        .where.not(planned_start_at: nil, planned_end_at: nil)
        .where.not(deployment_started_at: nil)

      on_schedule = release_schedule.where(
        "deployment_started_at >= planned_start_at AND deployment_completed_at <= planned_end_at"
      ).count

      change_completions = ChangeImplementationRecord
        .joins(:change_request)
        .where(operation: "Completed", occurred_at: period)
        .where.not(change_requests: { planned_end_at: nil })

      change_on_schedule = change_completions.where(
        "change_implementation_records.occurred_at <= change_requests.planned_end_at"
      ).count

      {
        days: days,
        start_at: start_at,
        end_at: now,
        change_total: changes.count,
        release_total: releases.count,
        change_statuses: change_counts,
        release_statuses: release_counts,
        risk_distribution: changes.group(:risk_level).count,
        change_success_rate: percentage(
          change_counts.fetch("Implemented", 0), change_outcomes
        ),
        release_success_rate: percentage(
          release_counts.fetch("Deployed", 0), release_outcomes
        ),
        cab_decisions: approvals.group(:decision).count,
        mean_approval_hours: lead_time&.to_f&.round(2),
        reviews_recorded: reviews.count,
        closures_recorded: closures.count,
        review_objectives: reviews.group(:objective_result).count,
        review_impacts: reviews.group(:service_impact).count,
        change_completion_on_time: change_on_schedule,
        change_completion_assessed: change_completions.count,
        release_schedule_compliant: on_schedule,
        release_schedule_assessed: release_schedule.count,
        linked_configuration_items: ChangeConfigurationItem
          .where(change_request_id: changes.select(:id))
          .distinct.count(:cmdb_configuration_item_id),
        linked_tickets: ChangeTicketLink
          .where(change_request_id: changes.select(:id))
          .distinct.count(:itsm_ticket_id),
        direct_business_services: changes
          .where.not(cmdb_business_service_id: nil)
          .distinct.count(:cmdb_business_service_id),
        current_change_review_backlog: ChangeRequest
          .where(status: %w[Implemented Failed RolledBack])
          .where.not(id: EnterpriseImplementationReview
            .where.not(change_request_id: nil)
            .select(:change_request_id))
          .count,
        current_release_review_backlog: EnterpriseRelease
          .where(status: %w[Deployed Failed RolledBack])
          .where.not(id: EnterpriseImplementationReview
            .where.not(enterprise_release_id: nil)
            .select(:enterprise_release_id))
          .count,
        current_change_closure_backlog: ChangeRequest
          .where(status: %w[Implemented RolledBack])
          .where.not(id: EnterpriseGovernanceClosure
            .where.not(change_request_id: nil)
            .select(:change_request_id))
          .count,
        current_release_closure_backlog: EnterpriseRelease
          .where(status: %w[Deployed RolledBack])
          .where.not(id: EnterpriseGovernanceClosure
            .where.not(enterprise_release_id: nil)
            .select(:enterprise_release_id))
          .count
      }
    end

    def csv(days: 30)
      report = call(days: days)
      CSV.generate do |csv|
        csv << [ "Metric", "Category", "Value" ]

        report.each do |metric, value|
          if value.is_a?(Hash)
            value.sort.each do |category, count|
              csv << [
                safe_cell(metric),
                safe_cell(category),
                safe_cell(count)
              ]
            end
          else
            csv << [
              safe_cell(metric),
              "",
              safe_cell(value.nil? ? "N/A" : value)
            ]
          end
        end
      end
    end

    private

    def percentage(numerator, denominator)
      return nil if denominator.zero?

      (100.0 * numerator / denominator).round(2)
    end

    def safe_cell(value)
      return value if value.is_a?(Numeric)

      text = value.to_s

      if text.match?(/\A[[:space:]\u0000-\u001F]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]/) ||
         text.match?(/\A[\t\r\n]/)
        "'#{text}"
      else
        text
      end
    end
  end
end
