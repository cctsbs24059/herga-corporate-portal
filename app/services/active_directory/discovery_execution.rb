
# frozen_string_literal: true

module ActiveDirectory
  class DiscoveryExecution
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

    UserExecutionResult = Struct.new(
      :discovered_count,
      :created_count,
      :updated_count,
      :unchanged_count,
      :missing_count,
      keyword_init: true
    )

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

      @discovery_factory = discovery_factory
      @reconciliation_factory = reconciliation_factory

      @claimed = false
    end

    # ========================================================
    # EXECUTION ENTRY POINT
    # ========================================================

    def call
      claim_execution!

      checkpoint!

      return execute_groups! if @discovery_type == GROUP_DISCOVERY_TYPE

      if @discovery_type == INFRASTRUCTURE_DISCOVERY_TYPE
        return execute_infrastructure!
      end

      service = discovery_service(@domain)

      discovery_result =
        if user_discovery?
          service.call
        else
          service.discover
        end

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
    # DISCOVERY TYPE DISPATCH
    # ========================================================

    def execute_infrastructure!
      population = ComputerDiscovery.new(domain: @domain).call

      checkpoint!

      with_execution_lock do |run, forest, domain|
        verify_running!(run)
        verify_eligibility!(forest, domain)

        result = ComputerReconciliation.new(
          domain: domain,
          discovery_result: population,
          discovery_run: run
        ).call

        accounted = result.created +
                    result.updated +
                    result.unchanged +
                    result.retired_preserved

        unless accounted == result.discovered &&
               result.discovered == population.count
          raise ExecutionError, "Infrastructure counters do not balance"
        end

        {
          objects_created: result.created,
          objects_updated: result.updated,
          objects_unchanged: result.unchanged
        }.each do |attribute, amount|
          run.increment_counter!(attribute, amount) if amount.positive?
        end

        run.record_event!(
          severity: "Information",
          event_type: "Discovery",
          message: "Infrastructure inventory reconciled",
          directory_domain: domain,
          object_type: "DirectoryDomain",
          object_identifier: domain.dns_name,
          details: {
            "computers_discovered" => result.discovered,
            "created" => result.created,
            "updated" => result.updated,
            "unchanged" => result.unchanged,
            "retired_preserved" => result.retired_preserved,
            "controllers_linked" => result.controllers_linked,
            "controllers_already_linked" => result.controllers_already_linked,
            "normalisation_warnings" => result.warnings.length,
            "missing_classification_performed" => false,
            "population_completeness_verified" => false
          }
        )

        if result.warnings.any?
          run.record_event!(
            severity: "Warning",
            event_type: "Validation",
            message: "Infrastructure observations contain directory warnings",
            directory_domain: domain,
            details: {
              "warning_observations" => result.warnings.length
            }
          )

          run.partial!(
            summary: "Infrastructure reconciled with directory warnings"
          )
        else
          run.succeed!(
            summary: "Infrastructure discovery completed"
          )
        end

        run
      end
    end

    def execute_groups!
      connection = DomainConnection.new(domain: @domain)

      population = GroupDiscovery.new(
        domain: @domain,
        connection: connection
      ).call

      checkpoint!

      with_execution_lock do |run, forest, domain|
        verify_running!(run)
        verify_eligibility!(forest, domain)

        result = GroupReconciliation.new(
          domain: domain,
          entries: population.entries,
          discovery_run: run,
          discovered_at: population.discovered_at
        ).call

        accounted = result.created +
                    result.updated +
                    result.unchanged +
                    result.retired_preserved

        unless result.discovered == accounted
          raise ExecutionError,
                "Group counters do not balance"
        end

        run.update!(
          groups_discovered: result.discovered,
          objects_created: result.created,
          objects_updated: result.updated,
          objects_unchanged:
            result.unchanged + result.retired_preserved
        )

        run.record_event!(
          severity: "Information",
          event_type: "Discovery",
          message: "Group identity phase committed",
          directory_domain: domain,
          details: {
            "discovered" => result.discovered,
            "retired_preserved" => result.retired_preserved,
            "population_completeness_verified" => false
          }
        )
      end

      checkpoint!

      primary = PrimaryGroupDiscovery.new(
        domain: @domain,
        connection: connection
      ).call

      checkpoint!

      by_group = primary.relationships.group_by do |row|
        row.fetch(:directory_group_id)
      end

      groups = @domain.directory_groups.active.where(
        directory_discovery_run_id: @run_id
      ).order(:id).to_a

      batches = groups.map do |group|
        checkpoint!

        direct = GroupMembershipDiscovery.new(
          group: group,
          connection: connection
        ).call

        checkpoint!

        [ group.id, direct ]
      end

      with_execution_lock do |run, forest, domain|
        verify_running!(run)
        verify_eligibility!(forest, domain)

        resolver = GroupMembershipResolution.new(
          forest: forest
        )

        totals = {
          direct: 0,
          primary: 0,
          created: 0,
          updated: 0,
          unchanged: 0
        }

        batches.each do |id, direct|
          group = domain.directory_groups.find(id)

          result = GroupMembershipReconciliation.new(
            group: group,
            direct_result: direct,
            primary_relationships: by_group.fetch(id, []),
            primary_discovered_at: primary.discovered_at,
            resolver: resolver,
            discovery_run: run
          ).call

          totals.each_key do |key|
            totals[key] += result.public_send(key)
          end
        end

        observed = totals[:direct] + totals[:primary]

        accounted = totals[:created] +
                    totals[:updated] +
                    totals[:unchanged]

        unless observed == accounted
          raise ExecutionError,
                "Membership counters do not balance"
        end

        run.update!(
          direct_memberships_discovered: totals[:direct],
          primary_memberships_discovered: totals[:primary],
          memberships_created: totals[:created],
          memberships_updated: totals[:updated],
          memberships_unchanged: totals[:unchanged]
        )

        omitted = primary.count - totals[:primary]

        gaps = primary.unmatched_users +
               primary.unmatched_groups +
               primary.missing_primary_group +
               omitted

        run.record_event!(
          severity: "Information",
          event_type: "Discovery",
          message: "Membership phase committed",
          directory_domain: domain,
          details: totals.stringify_keys.merge(
            "primary_gaps" => gaps,
            "population_completeness_verified" => false,
            "missing_classification_performed" => false
          )
        )

        if gaps.positive?
          run.partial!(
            summary: "Group discovery completed with unmatched primary observations"
          )
        else
          run.succeed!(
            summary: "Group and membership discovery completed"
          )
        end

        run
      end
    end

    def trust_discovery?
      @discovery_type == TRUST_DISCOVERY_TYPE
    end

    def user_discovery?
      @discovery_type == USER_DISCOVERY_TYPE
    end

    def discovery_service(domain)
      return @discovery_factory.call(domain) if @discovery_factory

      case @discovery_type
      when DISCOVERY_TYPE
        DomainControllerDiscovery.new(domain: domain)
      when TRUST_DISCOVERY_TYPE
        TrustDiscovery.new(domain: domain)
      when USER_DISCOVERY_TYPE
        UserDiscovery.new(domain: domain)
      else
        raise ConfigurationError,
              "Unsupported directory discovery execution"
      end
    end

    def reconciliation_service(domain)
      return @reconciliation_factory.call(domain) if
        @reconciliation_factory

      case @discovery_type
      when DISCOVERY_TYPE
        DomainControllerReconciliation.new(domain: domain)
      when TRUST_DISCOVERY_TYPE
        TrustReconciliation.new(domain: domain)
      else
        raise ConfigurationError,
              "Unsupported directory reconciliation execution"
      end
    end

    def reconcile_users!(run, domain, discovery_result)
      unless discovery_result.is_a?(UserDiscovery::Result) &&
             discovery_result.domain_id == domain.id &&
             discovery_result.domain_name.to_s.casecmp?(
               domain.dns_name
             ) &&
             discovery_result.entries.is_a?(Array)

        raise ConfigurationError,
              "Invalid user discovery result scope"
      end

      if @reconciliation_factory
        service = @reconciliation_factory.call(domain)
      else
        service = UserReconciliation.new(
          domain: domain,
          entries: discovery_result.entries,
          discovery_run: run,
          discovered_at: discovery_result.discovered_at
        )
      end

      result = service.call

      unless result.is_a?(UserReconciliation::Result) &&
             result.domain_id == domain.id

        raise ExecutionError,
              "Invalid user reconciliation result scope"
      end

      counters = [
        result.discovered,
        result.created,
        result.updated,
        result.unchanged
      ]

      unless counters.all? do |amount|
        amount.is_a?(Integer) && amount >= 0
      end
        raise ExecutionError,
              "Invalid user reconciliation counters"
      end

      unless result.discovered == discovery_result.entries.length &&
             result.discovered ==
               result.created + result.updated + result.unchanged

        raise ExecutionError,
              "User reconciliation counters do not balance"
      end

      UserExecutionResult.new(
        discovered_count: result.discovered,
        created_count: result.created,
        updated_count: result.updated,
        unchanged_count: result.unchanged,
        missing_count: 0
      ).freeze
    end

    def discovery_counter
      case @discovery_type
      when USER_DISCOVERY_TYPE
        :users_discovered
      when TRUST_DISCOVERY_TYPE
        :trusts_discovered
      else
        :domain_controllers_discovered
      end
    end

    def discovery_label
      case @discovery_type
      when INFRASTRUCTURE_DISCOVERY_TYPE
        "Infrastructure"
      when GROUP_DISCOVERY_TYPE
        "Group"
      when USER_DISCOVERY_TYPE
        "User"
      when TRUST_DISCOVERY_TYPE
        "Trust"
      else
        "Domain controller"
      end
    end

    def missing_inventory_message
      if trust_discovery?
        "Previously registered trusts were not observed"
      else
        "Previously registered controllers were not observed"
      end
    end

    def synchronise_discovery_status!(forest)
      return unless @discovery_type == DISCOVERY_TYPE

      DiscoveryStatusSynchronisation.new(forest: forest).call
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

      unless SUPPORTED_DISCOVERY_TYPES.include?(run.discovery_type) &&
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

        @discovery_type = run.discovery_type.dup.freeze

        run.start!

        synchronise_discovery_status!(forest)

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
          if user_discovery?
            reconcile_users!(
              run,
              domain,
              discovery_result
            )
          else
            reconciliation_service(domain).reconcile(
              discovery_result: discovery_result
            )
          end

        counters = {
          discovery_counter =>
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

        if user_discovery?
          details["missing"] = nil
          details["missing_classification_performed"] = false
          details["population_completeness_verified"] = false
        end

        run.record_event!(
          severity: "Information",
          event_type: "Discovery",
          message: "#{discovery_label} inventory reconciled",
          directory_domain: domain,
          object_type: "DirectoryDomain",
          object_identifier: domain.dns_name,
          details: details
        )

        if result.missing_count.positive?
          run.record_event!(
            severity: "Warning",
            event_type: "Validation",
            message: missing_inventory_message,
            directory_domain: domain,
            details: {
              "missing_count" => result.missing_count,
              "inventory_retained" => true
            }
          )

          run.partial!(
            summary: "Discovery completed with missing inventory"
          )

          synchronise_discovery_status!(run.directory_forest)
        else
          run.succeed!(
            summary: "#{discovery_label} discovery completed"
          )

          synchronise_discovery_status!(run.directory_forest)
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
            message: "#{discovery_label} discovery could not complete",
            directory_domain: domain
          )

          if @discovery_type == GROUP_DISCOVERY_TYPE &&
             run.groups_discovered.positive?
            run.partial!(
              summary: "Group identity phase committed; membership phase failed"
            )
          else
            run.fail!(
              error_message: "#{discovery_label} discovery execution failed"
            )
          end

          synchronise_discovery_status!(run.directory_forest)
        end

        run
      end
    end
  end
end
