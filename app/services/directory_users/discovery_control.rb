# frozen_string_literal: true

module DirectoryUsers
  class DiscoveryControl
    DISCOVERY_TYPE = "Users".freeze
    MAX_IDENTIFIER = 9_223_372_036_854_775_807

    class ControlError < StandardError; end
    class ConfigurationError < ControlError; end
    class ActorError < ControlError; end
    class SubmissionError < ControlError
      attr_reader :run_id

      def initialize(message, run_id:)
        @run_id = run_id
        super(message)
      end
    end

    def initialize(actor:)
      unless actor.is_a?(User) && actor.persisted?
        raise ActorError, "A persisted portal user is required"
      end

      @actor_id = actor.id
    end

    def available_domains
      current_actor!

      DirectoryDomain.order(:id).select(&:discovery_ready?)
    end

    def history(domain_id: nil)
      current_actor!

      relation = discovery_scope

      unless domain_id.nil?
        domain = find_domain!(domain_id)
        relation = relation.where(directory_domain_id: domain.id)
      end

      relation.order(created_at: :desc, id: :desc)
    end

    def find_run(run_id:)
      current_actor!

      discovery_scope.find(
        normalise_identifier(run_id)
      )
    end

    def start(domain_id:)
      actor = current_actor!
      domain = find_domain!(domain_id)

      if DirectoryDiscoveryRun.connection.transaction_open?
        raise ConfigurationError,
              "User discovery requires a committed transaction boundary"
      end

      unless domain.discovery_ready?
        raise ConfigurationError,
              "User discovery is not enabled for this domain"
      end

      run = ActiveDirectory::DiscoveryRunStarter.new(
        domain: domain,
        initiated_by: actor,
        trigger_type: "Manual",
        discovery_type: DISCOVERY_TYPE
      ).call

      submit_run!(run)
    end

    def cancel(run_id:)
      actor = current_actor!
      run = find_run(run_id: run_id)

      ActiveDirectory::DiscoveryRunCancellation.new(
        run_id: run.id,
        execution_token: run.execution_token,
        actor: actor
      ).call

      run.reload
    end

    private

    def discovery_scope
      DirectoryDiscoveryRun.where(
        discovery_type: DISCOVERY_TYPE
      )
    end

    def current_actor!
      User.find(@actor_id)
    rescue ActiveRecord::RecordNotFound
      raise ActorError, "The initiating portal user is unavailable"
    end

    def find_domain!(identifier)
      DirectoryDomain.find(
        normalise_identifier(identifier)
      )
    end

    def normalise_identifier(value)
      identifier =
        case value
        when Integer
          value
        when String
          unless value.valid_encoding? &&
                 value.ascii_only? &&
                 value.bytesize.between?(1, 19) &&
                 value.match?(/\A[0-9]+\z/)
            raise ConfigurationError, "Invalid directory identifier"
          end

          value.to_i
        else
          raise ConfigurationError, "Invalid directory identifier"
        end

      unless identifier.between?(1, MAX_IDENTIFIER)
        raise ConfigurationError, "Invalid directory identifier"
      end

      identifier
    end

    def submit_run!(run)
      ActiveDirectory::DiscoveryJobSubmission.new(
        run_id: run.id,
        execution_token: run.execution_token
      ).call

    rescue ActiveDirectory::DiscoveryJobSubmission::SubmissionError
      raise SubmissionError.new(
        "User discovery was registered but submission could not be confirmed",
        run_id: run.id
      ), cause: nil
    end
  end
end
