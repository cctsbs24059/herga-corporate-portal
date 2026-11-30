
# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.5e.2 - Discovery Job Submission
#
# Responsibilities:
# - Validate registered discovery runs.
# - Enforce execution ownership.
# - Prevent duplicate job submission.
# - Reserve the Active Job identifier before enqueueing.
# - Submit the registered discovery job.
# - Preserve ambiguous submission outcomes for recovery.
#
# Application database and queue database transactions are
# deliberately treated as separate transaction boundaries.
# ============================================================

module ActiveDirectory
  class DiscoveryJobSubmission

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

    class SubmissionError < StandardError; end
    class OwnershipError < SubmissionError; end
    class ConfigurationError < SubmissionError; end
    class StateError < SubmissionError; end
    class DuplicateSubmissionError < SubmissionError; end
    class TransactionBoundaryError < SubmissionError; end
    class QueueSubmissionError < SubmissionError; end

    def initialize(run_id:, execution_token:)

      @run_id = run_id
      @execution_token = execution_token.to_s.dup.freeze

    end

    # ========================================================
    # PUBLIC SUBMISSION INTERFACE
    # ========================================================

    def call

      verify_transaction_boundary!

      job = reserve_job!

      submit_job!(job)

      DirectoryDiscoveryRun.find(@run_id)

    end

    private

    # ========================================================
    # TRANSACTION BOUNDARY
    # ========================================================

    def verify_transaction_boundary!

      if DirectoryDiscoveryRun.connection.transaction_open?

        raise TransactionBoundaryError,
              "Discovery submission requires a committed run"

      end

    end

    # ========================================================
    # EXECUTION OWNERSHIP
    # ========================================================

    def verify_ownership!(run)

      expected = run.execution_token.to_s

      valid =
        expected.present? &&
        @execution_token.present? &&
        ActiveSupport::SecurityUtils.secure_compare(
          expected,
          @execution_token
        )

      unless valid

        raise OwnershipError,
              "Invalid directory discovery execution token"

      end

    end

    # ========================================================
    # JOB IDENTIFIER RESERVATION
    # ========================================================

    def reserve_job!

      snapshot = DirectoryDiscoveryRun.find(@run_id)

      verify_ownership!(snapshot)

      unless SUPPORTED_DISCOVERY_TYPES.include?(snapshot.discovery_type) &&
             snapshot.directory_domain_id.present?

        raise ConfigurationError,
              "Unsupported directory discovery submission"

      end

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
          @run_id
        )

        verify_ownership!(run)

        verify_scope!(run, forest, domain)

        verify_eligibility!(forest, domain)

        verify_execution_support!(run)

        unless run.pending?

          raise StateError,
                "Directory discovery is not pending"

        end

        if run.active_job_id.present?

          raise DuplicateSubmissionError,
                "Directory discovery job already reserved"

        end

        job = DirectoryDiscoveryJob.new(
          run.id,
          @execution_token
        )

        run.update!(
          active_job_id: job.job_id
        )

        run.record_event!(
          severity: "Information",
          event_type: "Lifecycle",
          message: "Directory discovery job identifier reserved",
          directory_domain: domain,
          details: {
            "active_job_id" => job.job_id
          }
        )

        job

      end

    end

    # ========================================================
    # SCOPE AND CONFIGURATION
    # ========================================================

    def verify_scope!(run, forest, domain)

      unless SUPPORTED_DISCOVERY_TYPES.include?(run.discovery_type) &&
             run.directory_forest_id == forest.id &&
             run.directory_domain_id == domain.id &&
             domain.directory_forest_id == forest.id

        raise ConfigurationError,
              "Directory discovery scope is invalid"

      end

    end

    def verify_execution_support!(run)

      return if DiscoveryExecution::SUPPORTED_DISCOVERY_TYPES.include?(
        run.discovery_type
      )

      raise ConfigurationError,
            "Directory discovery execution is not implemented for this type"

    end

    def verify_eligibility!(forest, domain)

      unless forest.discovery_ready? &&
             domain.discovery_ready?

        raise ConfigurationError,
              "Directory discovery is not enabled"

      end

    end

    # ========================================================
    # BACKGROUND JOB SUBMISSION
    # ========================================================

    def submit_job!(job)

      begin

        submitted = job.enqueue

        unless submitted &&
               job.successfully_enqueued?

          raise QueueSubmissionError,
                "Directory discovery queue submission unsuccessful"

        end

      rescue StandardError => error

        Rails.logger.warn(
          "Directory discovery submission unsuccessful: " \
          "#{error.class.name}"
        )

        record_submission_uncertainty!(job)

        raise QueueSubmissionError,
              "Directory discovery queue submission could not be confirmed",
              cause: nil

      end

      record_submission_success!(job)

    end

    # ========================================================
    # SUBMISSION SUCCESS EVENT
    # ========================================================

    def record_submission_success!(job)

      with_reserved_run(job) do |run|

        run.record_event!(
          severity: "Information",
          event_type: "Lifecycle",
          message: "Directory discovery job submitted",
          directory_domain: run.directory_domain,
          details: {
            "active_job_id" => job.job_id
          }
        )

      end

    rescue StandardError => error

      # The job may already have been accepted by the queue.
      # Never automatically enqueue it again because recording
      # its submission event failed.

      Rails.logger.warn(
        "Directory discovery submission event unavailable: " \
        "#{error.class.name}"
      )

    end

    # ========================================================
    # AMBIGUOUS SUBMISSION OUTCOME
    # ========================================================

    def record_submission_uncertainty!(job)

      with_reserved_run(job) do |run|

        if run.pending?

          run.record_event!(
            severity: "Warning",
            event_type: "Failure",
            message: "Directory discovery queue submission could not be confirmed",
            directory_domain: run.directory_domain,
            details: {
              "active_job_id" => job.job_id,
              "submission_confirmation" => "Unknown",
              "automatic_resubmission" => false
            }
          )

        end

      end

    rescue StandardError => error

      Rails.logger.warn(
        "Directory discovery submission recovery event unavailable: " \
        "#{error.class.name}"
      )

    end

    # ========================================================
    # RESERVED RUN VERIFICATION
    # ========================================================

    def with_reserved_run(job)

      DirectoryDiscoveryRun.transaction(
        requires_new: true
      ) do

        run = DirectoryDiscoveryRun.lock.find(
          @run_id
        )

        verify_ownership!(run)

        unless run.active_job_id == job.job_id

          raise OwnershipError,
                "Directory discovery job reservation mismatch"

        end

        yield run

      end

    end

  end
end
