module Cmdb
  class ReconciliationHealth
    FRESHNESS_THRESHOLD = 60.minutes
    STALE_THRESHOLD = 120.minutes

    def self.call(now: Time.current)
      new(now: now).call
    end

    def initialize(now:)
      @now = now
    end

    def call
      systems = Reconciler::SOURCE_ORDER.map do |system|
        assess_system(system)
      end

      states = systems.map { |system| system[:health] }

      overall =
        if states.include?("Failed")
          "Failed"
        elsif states.include?("Partial")
          "Partial"
        elsif states.include?("Running")
          "Running"
        elsif states.include?("NeverReconciled")
          "NeverReconciled"
        elsif states.include?("Stale")
          "Stale"
        elsif states.include?("Due")
          "Due"
        else
          "Healthy"
        end

      {
        health: overall,
        assessed_at: @now,
        systems: systems,
        configuration_items: CmdbConfigurationItem.count,
        source_references: CmdbSourceReference.count,
        reconciliation_runs: CmdbReconciliationRun.count,
        error_events: CmdbReconciliationEvent.where(
          severity: "Error"
        ).count
      }
    end

    private

    def assess_system(system)
      scope = CmdbReconciliationRun.where(
        source_system: system
      )

      latest = scope.order(
        created_at: :desc,
        id: :desc
      ).first

      successful = scope.where(
        status: "Successful"
      ).where.not(
        completed_at: nil
      ).order(
        completed_at: :desc,
        id: :desc
      ).first

      age =
        if successful
          [
            (@now - successful.completed_at).to_i,
            0
          ].max
        end

      health =
        if latest.nil?
          "NeverReconciled"
        elsif latest.status == "Running"
          "Running"
        elsif latest.status == "Failed"
          "Failed"
        elsif latest.status == "Partial"
          "Partial"
        elsif successful.nil?
          "NeverReconciled"
        elsif age >= STALE_THRESHOLD.to_i
          "Stale"
        elsif age >= FRESHNESS_THRESHOLD.to_i
          "Due"
        else
          "Healthy"
        end

      {
        source_system: system,
        health: health,
        latest_run_id: latest&.id,
        latest_status: latest&.status,
        last_successful_at: successful&.completed_at,
        age_seconds: age,
        records_examined: latest&.records_examined || 0,
        records_failed: latest&.records_failed || 0
      }
    end
  end
end
