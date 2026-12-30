module Releases
  class Governance
    LOCK_KEY = 825005

    ACTIVE_RELEASE_STATUSES = %w[
      Draft Planned Ready Deploying Failed
    ].freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:change_read)
    end

    def register!(name:, version:, release_type:, description:)
      authorize!(:change_manage)

      locked_transaction do
        release = EnterpriseRelease.create!(
          name: name,
          version: version,
          release_type: release_type,
          description: description,
          owner: @actor,
          status: "Draft"
        )

        audit!(
          release, "Registered",
          "Enterprise release registered", {}
        )

        release
      end
    end

    def link_change!(id:, change_id:, rationale:)
      authorize!(:change_manage)
      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, [ "Draft" ])

        change = ChangeRequest.lock.find(change_id)

        if %w[
          Rejected Cancelled Implementing Implemented Failed RolledBack
        ].include?(change.status)
          conflict!("Change is not eligible for release association")
        end

        existing = EnterpriseReleaseChange
          .joins(:enterprise_release)
          .where(change_request_id: change.id)
          .where(
            enterprise_releases: {
              status: ACTIVE_RELEASE_STATUSES
            }
          )

        conflict!("Change already belongs to an active release") if
          existing.exists?

        release.enterprise_release_changes.create!(
          change_request: change,
          linked_by: @actor,
          rationale: reason
        )

        audit!(
          release,
          "ChangeLinked",
          reason,
          {},
          change_request_id: change.id,
          change_number: change.change_number
        )

        release
      end
    end

    def plan!(id:, starts_at:, ends_at:, deployment_plan:,
              test_plan:, rollback_plan:, success_criteria:,
              rationale:)
      authorize!(:change_manage)

      reason = evidence!(rationale, maximum: 2000)
      start_at = parse_time!(starts_at)
      end_at = parse_time!(ends_at)

      conflict!("Release start must be in the future") unless
        start_at > Time.current

      conflict!("Invalid release period") unless end_at > start_at

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, %w[Draft Planned])

        conflict!("At least one associated change required") unless
          release.change_requests.exists?

        previous = snapshot(release)

        release.update!(
          status: "Planned",
          planned_start_at: start_at,
          planned_end_at: end_at,
          deployment_plan: evidence!(deployment_plan),
          test_plan: evidence!(test_plan),
          rollback_plan: evidence!(rollback_plan),
          success_criteria: evidence!(success_criteria)
        )

        audit!(release, "Planned", reason, previous)

        release
      end
    end

    def assess!(id:, rationale:)
      authorize!(:change_manage)

      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, %w[Planned Ready])

        conflict!("Release period has expired") unless
          release.planned_end_at > Time.current

        readiness = validate_readiness!(release)
        previous = snapshot(release)

        release.update!(status: "Ready")

        audit!(
          release, "ReadinessConfirmed", reason,
          previous, readiness: readiness
        )

        release
      end
    end

    def start!(id:, evidence:)
      authorize!(:change_manage)
      reason = evidence!(evidence)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, [ "Ready" ])

        now = Time.current

        unless release.planned_start_at <= now &&
               now < release.planned_end_at
          conflict!("Outside release deployment period")
        end

        readiness = validate_readiness!(release)
        previous = snapshot(release)

        release.update!(
          status: "Deploying",
          deployment_started_at: now
        )

        audit!(
          release, "DeploymentStarted", reason,
          previous, readiness: readiness
        )

        release
      end
    end

    def complete!(id:, evidence:)
      authorize!(:change_manage)
      reason = evidence!(evidence)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, [ "Deploying" ])

        changes = locked_changes(release)

        conflict!("Every associated change must be Implemented") unless
          changes.any? && changes.all? { |c|
            c.status == "Implemented"
          }

        changes.each do |change|
          unless change.change_implementation_records
            .where(operation: "Completed")
            .where("occurred_at >= ?", release.deployment_started_at)
            .exists?
            conflict!("Completion evidence missing for #{change.change_number}")
          end
        end

        previous = snapshot(release)

        release.update!(
          status: "Deployed",
          deployment_completed_at: Time.current
        )

        audit!(
          release, "DeploymentCompleted",
          reason, previous,
          changes: change_snapshot(changes)
        )

        release
      end
    end

    def fail!(id:, evidence:)
      authorize!(:change_manage)
      reason = evidence!(evidence)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, [ "Deploying" ])

        previous = snapshot(release)

        release.update!(status: "Failed")

        audit!(
          release, "DeploymentFailed",
          reason, previous,
          changes: change_snapshot(locked_changes(release))
        )

        release
      end
    end

    def rollback!(id:, successful:, evidence:)
      authorize!(:change_manage)

      unless [ true, false ].include?(successful)
        conflict!("Explicit recovery outcome required")
      end

      reason = evidence!(evidence)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, [ "Failed" ])

        changes = locked_changes(release)
        previous = snapshot(release)

        if successful
          unresolved = changes.select do |change|
            %w[Implementing Implemented Failed].include?(change.status)
          end

          if unresolved.any?
            conflict!("Associated changes still require recovery")
          end

          release.update!(
            status: "RolledBack",
            deployment_completed_at: Time.current
          )
        end

        audit!(
          release,
          successful ? "RollbackCompleted" : "RollbackFailed",
          reason,
          previous,
          changes: change_snapshot(changes)
        )

        release
      end
    end

    def reopen_plan!(id:, rationale:)
      authorize!(:change_manage)
      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, %w[Planned Ready])

        previous = snapshot(release)

        release.update!(status: "Draft")

        audit!(
          release, "PlanningReopened",
          reason, previous
        )

        release
      end
    end

    def cancel!(id:, rationale:)
      authorize!(:change_manage)
      reason = evidence!(rationale, maximum: 2000)

      locked_transaction do
        release = EnterpriseRelease.lock.find(id)
        require_status!(release, %w[Draft Planned Ready])

        previous = snapshot(release)

        release.update!(status: "Cancelled")

        audit!(
          release, "Cancelled",
          reason, previous
        )

        release
      end
    end

    private

    def authorize!(permission)
      Changes::Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def conflict!(message)
      raise Changes::WorkflowConflict, message
    end

    def evidence!(value, maximum: 20000)
      text = value.to_s.strip

      unless text.length.between?(10, maximum)
        conflict!("Evidence must contain 10 to #{maximum} characters")
      end

      text
    end

    def parse_time!(value)
      return value if value.is_a?(Time) ||
        value.is_a?(ActiveSupport::TimeWithZone)

      text = value.to_s

      unless text.match?(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}\z/)
        conflict!("Use UTC date and time format")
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
      EnterpriseRelease.transaction do
        # Acquire the existing scheduling lock first so that
        # readiness cannot race a scheduling operation.
        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Changes::Scheduling::LOCK_KEY})"
        )

        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{LOCK_KEY})"
        )

        yield
      end
    end

    def require_status!(release, statuses)
      unless statuses.include?(release.status)
        conflict!("Operation unavailable in #{release.status}")
      end
    end

    def locked_changes(release)
      ChangeRequest.where(
        id: release.enterprise_release_changes
          .select(:change_request_id)
      ).order(:id).lock.to_a
    end

    def validate_readiness!(release)
      conflict!("Valid release plan required") unless release.valid?

      changes = locked_changes(release)

      conflict!("At least one associated change required") if
        changes.empty?

      scheduler = Changes::Scheduling.new(
        actor: @actor,
        roles: @roles
      )

      results = changes.map do |change|
        unless change.status == "Scheduled"
          conflict!("#{change.change_number} is not Scheduled")
        end

        unless change.planned_start_at &&
               change.planned_end_at &&
               change.planned_start_at >= release.planned_start_at &&
               change.planned_end_at <= release.planned_end_at
          conflict!("#{change.change_number} falls outside release period")
        end

        unless change.planned_end_at > Time.current
          conflict!("#{change.change_number} schedule has expired")
        end

        # Reuse the accepted WP4 readiness policy without
        # duplicating its CAB, blackout or CMDB conflict logic.
        impact = scheduler.send(
          :readiness!,
          change,
          change.change_maintenance_window,
          change.planned_start_at,
          change.planned_end_at
        )

        {
          change_id: change.id,
          change_number: change.change_number,
          status: change.status,
          risk_level: change.risk_level,
          planned_start_at: change.planned_start_at,
          planned_end_at: change.planned_end_at,
          impact: impact
        }
      end

      {
        assessed_at: Time.current,
        associated_changes: results
      }
    end

    def snapshot(release)
      release.attributes.except("created_at", "updated_at")
    end

    def change_snapshot(changes)
      changes.map do |change|
        {
          id: change.id,
          change_number: change.change_number,
          status: change.status
        }
      end
    end

    def audit!(release, action, evidence, previous, **details)
      release.enterprise_release_events.create!(
        actor: @actor,
        action: action,
        evidence: evidence,
        previous_values: previous,
        new_values: snapshot(release).merge(details),
        occurred_at: Time.current
      )
    end
  end
end
