# frozen_string_literal: true

module DirectoryGroups
  class DiscoveryControl
    class ConfigurationError < StandardError; end
    class ActorError < StandardError; end

    class SubmissionError < StandardError
      attr_reader :run_id

      def initialize(run_id)
        @run_id = run_id
        super("Group discovery submission is unconfirmed")
      end
    end

    def initialize(actor:)
      unless actor.is_a?(User) && actor.persisted?
        raise ActorError, "A persisted portal user is required"
      end

      @actor = actor
    end

    def available_domains
      DirectoryDomain.includes(:directory_forest)
                     .order(:dns_name)
                     .select(&:discovery_ready?)
    end

    def history(domain_id: nil)
      relation = DirectoryDiscoveryRun.where(
        discovery_type: "Groups"
      )

      if domain_id.present?
        relation = relation.where(
          directory_domain_id: validated_id(domain_id)
        )
      end

      relation.order(id: :desc)
    end

    def find_run(run_id:)
      history.find(validated_id(run_id))
    end

    def start(domain_id:)
      domain = DirectoryDomain.find(validated_id(domain_id))

      unless domain.discovery_ready?
        raise ConfigurationError, "Domain discovery is unavailable"
      end

      run = ActiveDirectory::DiscoveryRunStarter.new(
        domain: domain,
        initiated_by: @actor,
        trigger_type: "Manual",
        discovery_type: "Groups"
      ).call

      begin
        ActiveDirectory::DiscoveryJobSubmission.new(
          run_id: run.id,
          execution_token: run.execution_token
        ).call
      rescue StandardError => error
        Rails.logger.error(
          "Group discovery submission #{run.id}: #{error.class.name}"
        )

        raise SubmissionError.new(run.id)
      end

      run.reload
    end

    def cancel(run_id:)
      run = find_run(run_id: run_id)

      ActiveDirectory::DiscoveryRunCancellation.new(
        run_id: run.id,
        execution_token: run.execution_token,
        actor: @actor
      ).call

      run.reload
    end

    private

    def validated_id(value)
      unless value.is_a?(String) &&
             value.ascii_only? &&
             value.bytesize.between?(1, 18) &&
             value.match?(/\A[1-9][0-9]*\z/)
        raise ConfigurationError, "Invalid directory identifier"
      end

      value.to_i
    end
  end
end
