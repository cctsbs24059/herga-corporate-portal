
# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.5d - Directory Discovery Background Job
#
# Responsibilities:
# - Integrate enterprise directory discovery with Active Job.
# - Forward execution ownership information.
# - Delegate discovery execution to the execution service.
# - Prevent sensitive execution arguments from being logged.
# - Safely reject invalid and duplicate execution requests.
#
# This job does not:
# - Register discovery runs.
# - Independently perform LDAP operations.
# - Independently persist directory inventory.
# - Automatically schedule discovery.
# - Automatically retry failed discovery executions.
# - Modify Active Directory.
# ============================================================

class DirectoryDiscoveryJob < ApplicationJob

  queue_as :default

  # Prevent execution tokens from appearing in standard
  # Active Job argument logging.

  self.log_arguments = false

  # ==========================================================
  # EXECUTION
  # ==========================================================

  def perform(run_id, execution_token)

    validate_execution_arguments!(
      run_id,
      execution_token
    )

    execution =
      ActiveDirectory::DiscoveryExecution.new(
        run_id: run_id,
        execution_token: execution_token
      )

    run = execution.call

    Rails.logger.info(
      "Directory discovery job completed: " \
      "run_id=#{run.id}, status=#{run.status}"
    )

    run

  rescue ActiveDirectory::DiscoveryExecution::OwnershipError

    Rails.logger.warn(
      "Directory discovery job rejected: " \
      "invalid execution ownership"
    )

    nil

  rescue ActiveDirectory::DiscoveryExecution::StateError

    Rails.logger.info(
      "Directory discovery job skipped: " \
      "execution state does not permit processing"
    )

    nil

  rescue ActiveRecord::RecordNotFound

    Rails.logger.warn(
      "Directory discovery job rejected: " \
      "required execution record unavailable"
    )

    nil

  end

  # ==========================================================
  # PRIVATE IMPLEMENTATION
  # ==========================================================

  private

  def validate_execution_arguments!(
    run_id,
    execution_token
  )

    unless run_id.is_a?(Integer) &&
           run_id.positive?

      raise ActiveDirectory::DiscoveryExecution::OwnershipError,
            "Invalid directory discovery run identifier"
    end

    unless execution_token.is_a?(String) &&
           DirectoryForest::GUID_FORMAT.match?(
             execution_token
           )

      raise ActiveDirectory::DiscoveryExecution::OwnershipError,
            "Invalid directory discovery execution token"
    end

    true

  end

end
