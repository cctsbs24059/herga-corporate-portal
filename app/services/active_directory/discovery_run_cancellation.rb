
# frozen_string_literal: true

module ActiveDirectory
  class DiscoveryRunCancellation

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

    class CancellationError < StandardError; end
    class OwnershipError < CancellationError; end
    class ConfigurationError < CancellationError; end
    class StateError < CancellationError; end
    class ActorError < CancellationError; end

    # ========================================================
    # INITIALISATION
    # ========================================================

    def initialize(run_id:, execution_token:, actor: nil)

      @run_id = run_id

      @actor_id =
        actor.id if actor.is_a?(User) && actor.persisted?

      @execution_token =
        execution_token.to_s.dup.freeze

    end

    # ========================================================
    # PUBLIC CANCELLATION INTERFACE
    # ========================================================

    def call

      snapshot = DirectoryDiscoveryRun.find(@run_id)

      verify_ownership!(snapshot)

      verify_discovery_type!(snapshot)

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

        verify_discovery_type!(run)

        verify_scope!(
          run,
          forest,
          domain
        )

        unless run.pending? || run.running?

          raise StateError,
                "Directory discovery cannot be cancelled"

        end

        actor = verify_actor!

        previous_status = run.status

        run.cancel!(
          reason: "Directory discovery cancellation requested"
        )

        run.record_event!(
          severity: "Information",
          event_type: "Cancellation",
          message: "Administrative cancellation recorded",
          directory_domain: domain,
          details: {
            "action" => "Manual Cancellation",
            "actor_id" => actor.id,
            "actor_username" => actor.username,
            "previous_status" => previous_status,
            "resulting_status" => run.status
          }
        )

        if run.discovery_type == DISCOVERY_TYPE
          DiscoveryStatusSynchronisation.new(
            forest: forest
          ).call
        end

        run

      end

    rescue ActiveRecord::RecordNotFound

      raise ConfigurationError,
            "Directory discovery configuration is unavailable",
            cause: nil

    end

    private

    # ========================================================
    # ADMINISTRATIVE ACTOR VALIDATION
    # ========================================================

    def verify_actor!

      unless @actor_id.present?

        raise ActorError,
              "A persisted cancellation actor is required"

      end

      actor = User.find_by(id: @actor_id)

      unless actor && actor.username.present?

        raise ActorError,
              "The cancellation actor is unavailable"

      end

      actor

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
    # DISCOVERY TYPE VALIDATION
    # ========================================================

    def verify_discovery_type!(run)

      unless SUPPORTED_DISCOVERY_TYPES.include?(run.discovery_type) &&
             run.directory_domain_id.present?

        raise ConfigurationError,
              "Unsupported directory discovery cancellation"

      end

    end

    # ========================================================
    # DIRECTORY SCOPE VALIDATION
    # ========================================================

    def verify_scope!(run, forest, domain)

      unless run.directory_forest_id == forest.id &&
             run.directory_domain_id == domain.id &&
             domain.directory_forest_id == forest.id

        raise ConfigurationError,
              "Directory discovery scope is invalid"

      end

    end

  end
end
