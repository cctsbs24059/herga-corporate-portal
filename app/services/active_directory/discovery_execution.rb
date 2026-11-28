
# frozen_string_literal: true

module ActiveDirectory
  class DiscoveryExecution
    DISCOVERY_TYPE = "Domain Controllers".freeze

    class ExecutionError < StandardError; end
    class OwnershipError < ExecutionError; end
    class ConfigurationError < ExecutionError; end
    class StateError < ExecutionError; end

    def initialize(
      run_id:,
      execution_token:,
      discovery_factory: nil,
      reconciliation_factory: nil
    )
      @run_id = run_id
      @execution_token = execution_token.to_s.dup.freeze

      @discovery_factory = discovery_factory ||
        ->(domain) {
          DomainControllerDiscovery.new(domain: domain)
        }

      @reconciliation_factory = reconciliation_factory ||
        ->(domain) {
          DomainControllerReconciliation.new(domain: domain)
        }

      @claimed = false
    end

    # ========================================================
    # EXECUTION ENTRY POINT
    # ========================================================

    def call
      claim_execution!

      checkpoint!

      discovery_result =
        @discovery_factory.call(@domain).discover

      checkpoint!

      complete_execution!(discovery_result)

    rescue StandardError => error
      raise unless @claimed

      Rails.logger.warn(
        "Directory discovery execution failed: " \
        "#{error.class.name}"
      )

      fail_execution!
    end

    private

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

      unless run.discovery_type == DISCOVERY_TYPE &&
             run.directory_domain_id.present?

        raise ConfigurationError,
              "Unsupported directory discovery execution"
      end
    end

    # ========================================================
    # TRANSACTION AND LOCK ORDER
    # ========================================================

    def with_execution_lock
      snapshot = DirectoryDiscoveryRun.find(@run_id)

      verify_ownership!(snapshot)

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

        unless run.directory_forest_id == forest.id &&
               run.directory_domain_id == domain.id &&
               domain.directory_forest_id == forest.id

          raise ConfigurationError,
                "Directory discovery scope has changed"
        end

        yield run, forest, domain
      end
    end

    # ========================================================
    # CONFIGURATION VALIDATION
    # ========================================================

    def verify_eligibility!(forest, domain)
      unless forest.discovery_ready? &&
             domain.discovery_ready?

        raise ConfigurationError,
              "Directory discovery is not enabled"
      end
    end

    def verify_running!(run)
      unless run.running?
        raise StateError,
              "Directory discovery is no longer running"
      end
    end

    # ========================================================
    # CLAIM EXECUTION
    # ========================================================

    def claim_execution!
      if @claimed
        raise StateError,
              "Execution service has already been used"
      end

      with_execution_lock do |run, forest, domain|
        unless run.pending?
          raise StateError,
                "Directory discovery is not pending"
        end

        verify_eligibility!(forest, domain)

        run.start!

        DiscoveryStatusSynchronisation.new(forest: forest).call

        @domain = domain
      end

      @claimed = true
    end

    # ========================================================
    # HEARTBEAT AND CANCELLATION CHECKPOINT
    # ========================================================

    def checkpoint!
      with_execution_lock do |run, forest, domain|
        verify_running!(run)

        verify_eligibility!(forest, domain)

        run.heartbeat!
      end
    end

    # ========================================================
    # ATOMIC INVENTORY AND EXECUTION COMPLETION
    # ========================================================

    def complete_execution!(discovery_result)
      with_execution_lock do |run, forest, domain|
        verify_running!(run)

        verify_eligibility!(forest, domain)

        result =
          @reconciliation_factory.call(domain).reconcile(
            discovery_result: discovery_result
          )

        counters = {
          domain_controllers_discovered:
            result.discovered_count,

          objects_created:
            result.created_count,

          objects_updated:
            result.updated_count,

          objects_unchanged:
            result.unchanged_count
        }

        counters.each do |attribute, amount|
          next if amount.zero?

          run.increment_counter!(
            attribute,
            amount
          )
        end

        details = {
          "discovered" => result.discovered_count,
          "created" => result.created_count,
          "updated" => result.updated_count,
          "unchanged" => result.unchanged_count,
          "missing" => result.missing_count
        }

        run.record_event!(
          severity: "Information",
          event_type: "Discovery",
          message: "Domain controller inventory reconciled",
          directory_domain: domain,
          object_type: "DirectoryDomain",
          object_identifier: domain.dns_name,
          details: details
        )

        if result.missing_count.positive?
          run.record_event!(
            severity: "Warning",
            event_type: "Validation",
            message: "Previously registered controllers were not observed",
            directory_domain: domain,
            details: {
              "missing_count" => result.missing_count,
              "inventory_retained" => true
            }
          )

          run.partial!(
            summary: "Discovery completed with missing inventory"
          )

          DiscoveryStatusSynchronisation.new(forest: run.directory_forest).call
        else
          run.succeed!(
            summary: "Domain controller discovery completed"
          )

          DiscoveryStatusSynchronisation.new(forest: run.directory_forest).call
        end

        run
      end
    end

    # ========================================================
    # SANITISED FAILURE HANDLING
    # ========================================================

    def fail_execution!
      with_execution_lock do |run, _forest, domain|
        # Never overwrite cancellation or another terminal
        # execution state.

        if run.running?
          run.record_event!(
            severity: "Error",
            event_type: "Failure",
            message: "Domain controller discovery could not complete",
            directory_domain: domain
          )

          run.fail!(
            error_message:
              "Domain controller discovery execution failed"
          )

          DiscoveryStatusSynchronisation.new(forest: run.directory_forest).call
        end

        run
      end
    end
  end
end
