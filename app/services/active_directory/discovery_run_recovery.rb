
# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.5e.4a - Discovery Execution Recovery
#
# Responsibilities:
# - Identify expired Pending discovery executions.
# - Identify abandoned Running discovery executions.
# - Recheck recovery eligibility under database locks.
# - Preserve healthy and terminal executions.
# - Record sanitised recovery events.
# - Synchronise forest and domain discovery statuses.
#
# Recovery does not automatically resubmit background jobs.
# ============================================================

module ActiveDirectory
  class DiscoveryRunRecovery

    DISCOVERY_TYPE = "Domain Controllers".freeze
    TRUST_DISCOVERY_TYPE = "Trusts".freeze
    USER_DISCOVERY_TYPE = "Users".freeze
    GROUP_DISCOVERY_TYPE = "Groups".freeze
    INFRASTRUCTURE_DISCOVERY_TYPE = "Infrastructure".freeze

    SUPPORTED_DISCOVERY_TYPES = [
      DISCOVERY_TYPE,
      TRUST_DISCOVERY_TYPE,
      USER_DISCOVERY_TYPE,
      GROUP_DISCOVERY_TYPE,
      INFRASTRUCTURE_DISCOVERY_TYPE
    ].freeze

    DEFAULT_PENDING_TIMEOUT = 60.minutes

    DEFAULT_RUNNING_TIMEOUT = 30.minutes

    PENDING_RECOVERY_REASON =
      "Directory discovery exceeded its pending execution timeout".freeze

    RUNNING_RECOVERY_REASON =
      "Directory discovery execution heartbeat expired".freeze

    class RecoveryError < StandardError; end
    class ConfigurationError < RecoveryError; end

    Result = Struct.new(
      :examined_count,
      :cancelled_count,
      :failed_count,
      :skipped_count,
      :error_count,
      keyword_init: true
    )

    # ========================================================
    # INITIALISATION
    # ========================================================

    def initialize(
      pending_timeout: DEFAULT_PENDING_TIMEOUT,
      running_timeout: DEFAULT_RUNNING_TIMEOUT
    )

      @pending_timeout = validate_timeout!(
        pending_timeout
      )

      @running_timeout = validate_timeout!(
        running_timeout
      )

    end

    # ========================================================
    # PUBLIC RECOVERY INTERFACE
    # ========================================================

    def call

      result = Result.new(
        examined_count: 0,
        cancelled_count: 0,
        failed_count: 0,
        skipped_count: 0,
        error_count: 0
      )

      DirectoryDiscoveryRun
        .active_runs
        .where(discovery_type: SUPPORTED_DISCOVERY_TYPES)
        .find_each do |snapshot|

        result.examined_count += 1

        begin

          outcome = recover_run!(
            snapshot
          )

          case outcome

          when :cancelled
            result.cancelled_count += 1

          when :failed
            result.failed_count += 1

          else
            result.skipped_count += 1

          end

        rescue StandardError => error

          result.error_count += 1

          Rails.logger.warn(
            "Directory discovery recovery unsuccessful: " \
            "run_id=#{snapshot.id}, " \
            "error_class=#{error.class.name}"
          )

        end

      end

      result.freeze

    end

    private

    # ========================================================
    # TIMEOUT CONFIGURATION
    # ========================================================

    def validate_timeout!(value)

      unless value.is_a?(Numeric) ||
             value.is_a?(ActiveSupport::Duration)

        raise ConfigurationError,
              "Invalid discovery recovery timeout"

      end

      seconds = value.to_f

      unless seconds.finite? && seconds.positive?

        raise ConfigurationError,
              "Discovery recovery timeout must be positive"

      end

      seconds

    end

    # ========================================================
    # TRANSACTIONAL RECOVERY
    # ========================================================

    def recover_run!(snapshot)

      return :skipped unless
        snapshot.directory_domain_id.present?

      return :skipped unless
        recovery_required?(snapshot, Time.current)

      DirectoryDiscoveryRun.transaction(
        requires_new: true
      ) do

        forest = DirectoryForest.lock.find(
          snapshot.directory_forest_id
        )

        domain = DirectoryDomain.lock.find(
          snapshot.directory_domain_id
        )

        run = DirectoryDiscoveryRun.lock.find(
          snapshot.id
        )

        verify_scope!(
          run,
          forest,
          domain
        )

        now = Time.current

        # Recheck after acquiring locks.
        # A worker may have refreshed its heartbeat or
        # completed execution since the initial query.

        if run.pending? &&
           pending_expired?(run, now)

          recover_pending!(
            run,
            domain
          )

          if run.discovery_type == DISCOVERY_TYPE
            DiscoveryStatusSynchronisation.new(
              forest: forest
            ).call
          end

          :cancelled

        elsif run.running? &&
              running_expired?(run, now)

          recover_running!(
            run,
            domain
          )

          if run.discovery_type == DISCOVERY_TYPE
            DiscoveryStatusSynchronisation.new(
              forest: forest
            ).call
          end

          :failed

        else

          :skipped

        end

      end

    rescue ActiveRecord::RecordNotFound

      :skipped

    end

    # ========================================================
    # SCOPE VALIDATION
    # ========================================================

    def verify_scope!(run, forest, domain)

      unless SUPPORTED_DISCOVERY_TYPES.include?(run.discovery_type) &&
             run.directory_forest_id == forest.id &&
             run.directory_domain_id == domain.id &&
             domain.directory_forest_id == forest.id

        raise ConfigurationError,
              "Directory discovery recovery scope is invalid"

      end

    end

    # ========================================================
    # RECOVERY ELIGIBILITY
    # ========================================================

    def recovery_required?(run, now)

      if run.pending?

        pending_expired?(run, now)

      elsif run.running?

        running_expired?(run, now)

      else

        false

      end

    end

    def pending_expired?(run, now)

      reference_time = run.created_at

      return false unless reference_time.present?

      reference_time <= now - @pending_timeout

    end

    def running_expired?(run, now)

      reference_time =
        run.heartbeat_at ||
        run.started_at ||
        run.created_at

      return false unless reference_time.present?

      reference_time <= now - @running_timeout

    end

    # ========================================================
    # PENDING EXECUTION RECOVERY
    # ========================================================

    def recover_pending!(run, domain)

      run.record_event!(
        severity: "Warning",
        event_type: "Lifecycle",
        message: "Expired pending discovery identified for recovery",
        directory_domain: domain,
        details: {
          "recovery_type" => "Pending Timeout",
          "timeout_seconds" => @pending_timeout,
          "job_identifier_reserved" =>
            run.active_job_id.present?,
          "automatic_resubmission" => false
        }
      )

      run.cancel!(
        reason: PENDING_RECOVERY_REASON
      )

    end

    # ========================================================
    # RUNNING EXECUTION RECOVERY
    # ========================================================

    def recover_running!(run, domain)

      run.record_event!(
        severity: "Error",
        event_type: "Failure",
        message: "Abandoned directory discovery identified for recovery",
        directory_domain: domain,
        details: {
          "recovery_type" => "Heartbeat Timeout",
          "timeout_seconds" => @running_timeout,
          "automatic_resubmission" => false
        }
      )

      run.fail!(
        error_message: RUNNING_RECOVERY_REASON
      )

    end

  end
end
