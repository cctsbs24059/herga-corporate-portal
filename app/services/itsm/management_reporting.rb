module Itsm
  class ManagementReporting
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      Authorization.authorize!(
        actor: actor,
        roles: roles
      )
    end

    def call(days: 30, now: Time.current)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      days = Integer(days)

      unless [ 7, 30, 90, 365 ].include?(days)
        raise ArgumentError, "Invalid reporting period"
      end

      start_date = now - days.days

      tickets = ItsmTicket.all

      period = tickets.where(
        opened_at: start_date..now
      )

      outstanding = tickets.where.not(
        status: %w[Resolved Closed Cancelled]
      )

      resolved = tickets.where(
        resolved_at: start_date..now
      )

      completed_measurements = ItsmSlaMeasurement.where(
        completed_at: start_date..now,
        status: %w[Met Breached]
      )

      met = completed_measurements.where(
        status: "Met"
      ).count

      breached = completed_measurements.where(
        status: "Breached"
      ).count

      total_completed = met + breached

      linked_tickets = tickets.where(
        id: ItsmTicketCi.select(:itsm_ticket_id)
      )

      {
        assessed_at: now,
        period_days: days,
        period_start: start_date,
        total_tickets: tickets.count,
        opened_in_period: period.count,
        resolved_in_period: resolved.count,
        outstanding: outstanding.count,
        critical: outstanding.where(priority: "P1").count,
        unassigned: outstanding.where(
          itsm_assignment_group_id: nil
        ).count,
        type_distribution: period.group(:ticket_type).count,
        status_distribution: tickets.group(:status).count,
        priority_distribution: outstanding.group(:priority).count,
        group_workload: outstanding.group(
          :itsm_assignment_group_id
        ).count,
        linked_tickets: linked_tickets.count,
        unlinked_outstanding: outstanding.where.not(
          id: ItsmTicketCi.select(:itsm_ticket_id)
        ).count,
        linked_configuration_items: ItsmTicketCi
          .distinct.count(:cmdb_configuration_item_id),
        sla_completed: total_completed,
        sla_met: met,
        sla_breached: breached,
        sla_compliance_percentage: total_completed.zero? ?
          nil : (100.0 * met / total_completed).round(2),
        open_sla_breaches: ItsmSlaMeasurement.where(
          status: "Breached",
          completed_at: nil
        ).count,
        overdue_unassessed: ItsmSlaMeasurement.where(
          status: "Running",
          completed_at: nil
        ).where("due_at < ?", now).count,
        mean_resolution_minutes: mean_resolution(resolved),
        daily_opened: daily_counts(period, :opened_at),
        daily_resolved: daily_counts(resolved, :resolved_at)
      }
    end

    private

    def mean_resolution(scope)
      seconds = scope.where(
        "resolved_at >= opened_at"
      ).average(
        Arel.sql(
          "EXTRACT(EPOCH FROM (resolved_at - opened_at))"
        )
      )

      seconds.nil? ? nil : (seconds.to_f / 60).round(2)
    end

    def daily_counts(scope, column)
      unless %i[opened_at resolved_at].include?(column)
        raise ArgumentError, "Invalid reporting column"
      end

      scope.group(
        Arel.sql("DATE(#{column})")
      ).count.transform_keys(&:to_s)
    end
  end
end
