
# frozen_string_literal: true

module ActiveDirectory
  class DiscoveryStatusSynchronisation
    DISCOVERY_TYPE = "Domain Controllers".freeze

    COMPLETED_STATUSES = %w[
      Successful
      Partial
      Failed
    ].freeze

    RELEVANT_STATUSES = %w[
      Pending
      Running
      Successful
      Partial
      Failed
    ].freeze

    DOMAIN_FAILURE_MESSAGE =
      "Domain controller discovery failed".freeze

    DOMAIN_PARTIAL_MESSAGE =
      "Domain controller discovery completed with incomplete results".freeze

    FOREST_FAILURE_MESSAGE =
      "Domain controller discovery failed across active domains".freeze

    FOREST_PARTIAL_MESSAGE =
      "Domain controller discovery coverage is incomplete".freeze

    class SynchronisationError < StandardError; end
    class ConfigurationError < SynchronisationError; end

    # ==========================================================
    # INITIALISATION
    # ==========================================================

    def initialize(forest:)
      unless forest.is_a?(DirectoryForest) &&
             forest.persisted?

        raise ConfigurationError,
              "A registered directory forest is required"
      end

      @forest_id = forest.id
    end

    # ==========================================================
    # PUBLIC EXECUTION
    # ==========================================================

    def call
      DirectoryForest.transaction(requires_new: true) do
        forest = DirectoryForest.lock.find(@forest_id)

        domains = DirectoryDomain
                  .where(directory_forest_id: forest.id)
                  .order(:id)
                  .lock
                  .to_a

        domains.each do |domain|
          synchronise_domain!(forest, domain)
        end

        synchronise_forest!(forest, domains)

        forest
      end
    rescue ActiveRecord::RecordNotFound
      raise ConfigurationError,
            "Directory discovery configuration is unavailable"
    end

    private

    # ==========================================================
    # DISCOVERY HISTORY
    # ==========================================================

    def discovery_history(forest, domain)
      DirectoryDiscoveryRun.where(
        directory_forest_id: forest.id,
        directory_domain_id: domain.id,
        discovery_type: DISCOVERY_TYPE
      )
    end

    def latest_relevant_run(history)
      history
        .where(status: RELEVANT_STATUSES)
        .order(created_at: :desc, id: :desc)
        .first
    end

    def latest_completed_run(history)
      history
        .where(status: COMPLETED_STATUSES)
        .order(completed_at: :desc, id: :desc)
        .first
    end

    def latest_successful_run(history)
      history
        .where(status: "Successful")
        .order(completed_at: :desc, id: :desc)
        .first
    end

    # ==========================================================
    # DOMAIN STATUS SYNCHRONISATION
    # ==========================================================

    def synchronise_domain!(forest, domain)
      history = discovery_history(forest, domain)

      current_run = latest_relevant_run(history)

      completed_run = latest_completed_run(history)

      successful_run = latest_successful_run(history)

      discovery_status =
        current_run&.status || "Pending"

      attributes = {
        discovery_status: discovery_status,

        last_discovered_at:
          completed_run&.completed_at,

        last_successful_discovery_at:
          successful_run&.completed_at,

        last_discovery_error:
          domain_error(discovery_status)
      }

      persist_status!(domain, attributes)
    end

    def domain_error(discovery_status)
      case discovery_status
      when "Failed"
        DOMAIN_FAILURE_MESSAGE
      when "Partial"
        DOMAIN_PARTIAL_MESSAGE
      else
        nil
      end
    end

    # ==========================================================
    # FOREST STATUS SYNCHRONISATION
    # ==========================================================

    def synchronise_forest!(forest, domains)
      active_domains = domains.select do |domain|
        domain.status == "Active"
      end

      status = aggregate_forest_status(
        forest,
        active_domains
      )

      attributes = {
        discovery_status: status,

        last_discovered_at:
          active_domains
            .filter_map(&:last_discovered_at)
            .max,

        last_successful_discovery_at:
          forest_successful_timestamp(active_domains),

        last_discovery_error:
          forest_error(status)
      }

      persist_status!(forest, attributes)
    end

    # ==========================================================
    # FOREST AGGREGATION
    # ==========================================================

    def aggregate_forest_status(forest, active_domains)
      active_history = DirectoryDiscoveryRun.where(
        directory_forest_id: forest.id,
        directory_domain_id: active_domains.map(&:id),
        discovery_type: DISCOVERY_TYPE
      )

      return "Running" if active_history.running_runs.exists?

      return "Pending" if active_history.pending_runs.exists?

      return "Pending" if active_domains.empty?

      statuses = active_domains.map(&:discovery_status)

      return "Successful" if statuses.all? do |status|
        status == "Successful"
      end

      return "Failed" if statuses.all? do |status|
        status == "Failed"
      end

      return "Pending" if statuses.all? do |status|
        status == "Pending"
      end

      "Partial"
    end

    # ==========================================================
    # FOREST SUCCESSFUL DISCOVERY TIMESTAMP
    # ==========================================================

    def forest_successful_timestamp(active_domains)
      return nil if active_domains.empty?

      timestamps = active_domains.map(
        &:last_successful_discovery_at
      )

      return nil if timestamps.any?(&:nil?)

      timestamps.min
    end

    def forest_error(status)
      case status
      when "Failed"
        FOREST_FAILURE_MESSAGE
      when "Partial"
        FOREST_PARTIAL_MESSAGE
      else
        nil
      end
    end

    # ==========================================================
    # IDEMPOTENT STATUS PERSISTENCE
    # ==========================================================

    def persist_status!(record, attributes)
      record.assign_attributes(attributes)

      record.save! if record.changed?

      record
    end
  end
end
