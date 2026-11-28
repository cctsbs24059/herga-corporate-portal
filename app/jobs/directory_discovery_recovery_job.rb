
# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.5e.4b - Directory Discovery Recovery Job
#
# Responsibilities:
# - Invoke abandoned directory discovery recovery.
# - Record recovery execution metrics.
# - Expose unsuccessful recovery attempts.
# - Preserve existing directory discovery configuration.
#
# This job does not resubmit recovered discovery executions.
# ============================================================

class DirectoryDiscoveryRecoveryJob < ApplicationJob

  queue_as :default

  self.log_arguments = false

  class RecoveryJobError < StandardError; end

  # ==========================================================
  # BACKGROUND EXECUTION
  # ==========================================================

  def perform

    started_at = Process.clock_gettime(
      Process::CLOCK_MONOTONIC
    )

    Rails.logger.info(
      "Directory discovery recovery started"
    )

    result = ActiveDirectory::DiscoveryRunRecovery
             .new
             .call

    duration = (
      Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      ) - started_at
    ).round(3)

    log_recovery_result!(
      result,
      duration
    )

    if result.error_count.positive?

      raise RecoveryJobError,
            "One or more directory discovery recoveries failed"

    end

    result

  rescue StandardError => error

    Rails.logger.error(
      "Directory discovery recovery job failed: " \
      "error_class=#{error.class.name}"
    )

    raise RecoveryJobError,
          "Directory discovery recovery job could not complete",
          cause: nil

  end

  private

  # ==========================================================
  # OPERATIONAL METRICS
  # ==========================================================

  def log_recovery_result!(result, duration)

    message =
      "Directory discovery recovery completed: " \
      "examined=#{result.examined_count}, " \
      "cancelled=#{result.cancelled_count}, " \
      "failed=#{result.failed_count}, " \
      "skipped=#{result.skipped_count}, " \
      "errors=#{result.error_count}, " \
      "duration_seconds=#{duration}"

    if result.error_count.positive?

      Rails.logger.warn(message)

    else

      Rails.logger.info(message)

    end

  end

end
