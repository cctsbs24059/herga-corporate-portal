module Changes
  class Scheduling
    LOCK_KEY = 824004
    ACTIVE_STATUSES = %w[Scheduled Implementing Failed].freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:change_read)
    end

    def configure_window!(name:, window_type:, starts_at:, ends_at:, rationale:)
      authorize!(:change_manage)

      unless Array(@roles).include?(:portal_admin)
        raise AccessDenied, "Portal administrator required"
      end

      start_at = parse_time!(starts_at)
      end_at = parse_time!(ends_at)

      conflict!("Invalid window period") unless end_at > start_at
      conflict!("Window must end in the future") unless end_at > Time.current

      locked_transaction do
        if window_type == "Blackout"
          conflicts = ChangeRequest.where(status: ACTIVE_STATUSES)
            .where(
              "(planned_start_at < ? AND planned_end_at > ?) OR status IN ('Implementing', 'Failed')",
              end_at, start_at
            )

          conflict!("Blackout conflicts with an active change") if conflicts.exists?
        end

        ChangeMaintenanceWindow.create!(
          name: name,
          window_type: window_type,
          starts_at: start_at,
          ends_at: end_at,
          rationale: evidence!(rationale, maximum: 2000),
          configured_by: @actor
        )
      end
    end

    def schedule!(id:, window_id:, starts_at:, ends_at:, rationale:)
      authorize!(:change_manage)

      start_at = parse_time!(starts_at)
      end_at = parse_time!(ends_at)
      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        change = ChangeRequest.lock.find(id)

        require_status!(change, %w[Authorised Scheduled])

        conflict!("Start must be in the future") unless start_at > Time.current

        window = ChangeMaintenanceWindow.find(window_id)

        impact = readiness!(
          change,
          window,
          start_at,
          end_at
        )

        previous = snapshot(change)

        operation = change.status == "Scheduled" ?
          "Rescheduled" : "Scheduled"

        change.update!(
          status: "Scheduled",
          change_maintenance_window: window,
          planned_start_at: start_at,
          planned_end_at: end_at
        )

        record!(
          change,
          operation,
          reason,
          previous,
          impact: impact
        )

        change
      end
    end

    def unschedule!(id:, rationale:)
      authorize!(:change_manage)

      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        change = ChangeRequest.lock.find(id)
        require_status!(change, [ "Scheduled" ])

        previous = snapshot(change)

        change.update!(
          status: "Authorised",
          change_maintenance_window: nil,
          planned_start_at: nil,
          planned_end_at: nil
        )

        record!(change, "Unscheduled", reason, previous)

        change
      end
    end

    def start!(id:, evidence:)
      authorize!(:change_manage)

      reason = evidence!(evidence)

      locked_transaction do
        change = ChangeRequest.lock.find(id)
        require_status!(change, [ "Scheduled" ])

        now = Time.current

        conflict!("Outside scheduled implementation period") unless
          change.planned_start_at <= now &&
          now < change.planned_end_at

        impact = readiness!(
          change,
          change.change_maintenance_window,
          change.planned_start_at,
          change.planned_end_at
        )

        previous = snapshot(change)

        change.update!(status: "Implementing")

        record!(
          change,
          "Started",
          reason,
          previous,
          impact: impact
        )

        change
      end
    end

    def complete!(id:, evidence:)
      outcome!(
        id: id,
        from: [ "Implementing" ],
        to: "Implemented",
        operation: "Completed",
        evidence: evidence
      )
    end

    def fail!(id:, evidence:)
      outcome!(
        id: id,
        from: [ "Implementing" ],
        to: "Failed",
        operation: "Failed",
        evidence: evidence
      )
    end

    def rollback!(id:, successful:, evidence:)
      unless [ true, false ].include?(successful)
        conflict!("Explicit rollback outcome required")
      end

      outcome!(
        id: id,
        from: [ "Failed" ],
        to: successful ? "RolledBack" : "Failed",
        operation: successful ? "RolledBack" : "RollbackFailed",
        evidence: evidence
      )
    end

    private

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def evidence!(value, maximum: 20000)
      value = value.to_s.strip

      unless value.length.between?(10, maximum)
        conflict!("Evidence must contain 10 to #{maximum} characters")
      end

      value
    end

    def parse_time!(value)
      return value if value.is_a?(Time) ||
        value.is_a?(ActiveSupport::TimeWithZone)

      text = value.to_s

      unless text.match?(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}\z/)
        conflict!("Use the displayed UTC date and time format")
      end

      parsed = Time.iso8601("#{text}:00Z")

      unless parsed.utc.strftime("%Y-%m-%dT%H:%M") == text
        conflict!("Invalid date or time")
      end

      parsed
    rescue ArgumentError
      conflict!("Invalid date or time")
    end

    def locked_transaction
      ChangeRequest.transaction do
        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{LOCK_KEY})"
        )

        yield
      end
    end

    def require_status!(change, statuses)
      unless statuses.include?(change.status)
        conflict!("Operation unavailable in #{change.status}")
      end
    end

    def validate_approval!(change)
      assessment = change.change_risk_assessment

      conflict!("Valid risk assessment required") unless
        assessment && assessment.valid? &&
        change.risk_level == assessment.risk_level

      conflict!("Approval evidence missing") unless
        change.approved_by_id && change.approved_at

      conflict!("Independent approval required") if
        change.approved_by_id == change.requested_by_id

      decisions = change.change_approval_decisions
        .where(change_risk_assessment_id: assessment.id)

      conflict!("CAB rejection exists") if
        decisions.where(decision: "Reject").exists?

      active_ids = ChangeCabMembership.active
        .order(:id).lock.pluck(:user_id)

      approvals = decisions.where(
        decision: "Approve",
        decided_by_id: active_ids
      ).where.not(
        decided_by_id: change.requested_by_id
      ).count

      if approvals < assessment.required_approvals
        conflict!("Current CAB approval quorum not satisfied")
      end
    end

    def readiness!(change, window, start_at, end_at)
      validate_approval!(change)

      conflict!("Valid implementation plan required") unless
        change.change_plan && change.change_plan.valid?

      items = change.cmdb_configuration_items

      conflict!("At least one configuration item required") unless
        items.exists?

      conflict!("Retired configuration item linked") if
        items.where(status: "Retired").exists?

      if change.cmdb_business_service&.status == "Retired"
        conflict!("Linked business service is retired")
      end

      conflict!("Invalid implementation interval") unless
        end_at > start_at

      unless window &&
             window.window_type == "Maintenance" &&
             window.starts_at <= start_at &&
             window.ends_at >= end_at
        conflict!("Change must fit within a maintenance window")
      end

      if ChangeMaintenanceWindow
        .where(window_type: "Blackout")
        .overlapping(start_at, end_at).exists?
        conflict!("Implementation overlaps a blackout period")
      end

      impact = ImpactEvidence.call(change: change).deep_stringify_keys

      conflict!("Impact assessment is truncated") if impact["truncated"]

      own_cis = (
        items.pluck(:id) +
        Array(impact["affected_ci_ids"])
      ).uniq

      own_services = confirmed_service_ids(change, impact)

      others = ChangeRequest
        .where(status: ACTIVE_STATUSES)
        .where.not(id: change.id)
        .where(
          "(planned_start_at < ? AND planned_end_at > ?) OR status IN ('Implementing', 'Failed')",
          end_at, start_at
        )

      others.find_each do |other|
        other_impact = ImpactEvidence.call(
          change: other
        ).deep_stringify_keys

        conflict!("Conflicting change impact is incomplete") if
          other_impact["truncated"]

        other_cis = (
          other.cmdb_configuration_items.pluck(:id) +
          Array(other_impact["affected_ci_ids"])
        ).uniq

        if (own_cis & other_cis).any?
          conflict!("Configuration item conflict with #{other.change_number}")
        end

        if (own_services & confirmed_service_ids(other, other_impact)).any?
          conflict!("Business service conflict with #{other.change_number}")
        end
      end

      impact
    end

    def confirmed_service_ids(change, impact)
      (
        Array(impact["confirmed_services"]).map { |service|
          service.fetch("service_id")
        } + [ change.cmdb_business_service_id ]
      ).compact.uniq
    end

    def snapshot(change)
      change.attributes.slice(
        "status",
        "planned_start_at",
        "planned_end_at",
        "change_maintenance_window_id"
      )
    end

    def outcome!(id:, from:, to:, operation:, evidence:)
      authorize!(:change_manage)

      reason = evidence!(evidence)

      locked_transaction do
        change = ChangeRequest.lock.find(id)
        require_status!(change, from)

        previous = snapshot(change)

        change.update!(status: to)

        record!(change, operation, reason, previous)

        change
      end
    end

    def record!(change, operation, evidence, previous, impact: nil)
      details = {
        previous: previous,
        current: snapshot(change),
        impact: impact
      }

      change.change_implementation_records.create!(
        actor: @actor,
        operation: operation,
        evidence: evidence,
        details: details,
        occurred_at: Time.current
      )

      change.change_events.create!(
        actor: @actor,
        action: "Implementation#{operation}",
        rationale: evidence[0, 2000],
        previous_values: previous,
        new_values: snapshot(change),
        occurred_at: Time.current
      )
    end
  end
end
