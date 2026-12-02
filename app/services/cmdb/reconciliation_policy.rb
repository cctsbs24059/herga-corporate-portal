module Cmdb
  class ReconciliationPolicy
    SCHEDULE_INTERVAL = 30.minutes

    TRIGGERS = %w[
      Manual
      Scheduled
      Discovery
    ].freeze

    def self.call(trigger:, force: false, now: Time.current)
      new(
        trigger: trigger,
        force: force,
        now: now
      ).call
    end

    def initialize(trigger:, force:, now:)
      @trigger = trigger.to_s
      @force = force == true
      @now = now
    end

    def call
      return deny("UnsupportedTrigger") unless
        TRIGGERS.include?(@trigger)

      return deny("UnsupportedEnvironment") unless
        Rails.env.development?

      if @trigger == "Scheduled" &&
         ENV["HERGA_CMDB_SCHEDULED_RECONCILIATION"] != "true"

        return deny("ScheduledReconciliationDisabled")
      end

      if @trigger == "Discovery" &&
         ENV["HERGA_CMDB_DISCOVERY_RECONCILIATION"] != "true"

        return deny("DiscoveryReconciliationDisabled")
      end

      return deny("InvalidForceRequest") if
        @force && @trigger != "Manual"

      return deny("ClassificationCatalogueUnavailable") unless
        CmdbCiType.active.count >= 71 &&
        CmdbRelationshipType.active.count >= 20

      health = ReconciliationHealth.call(now: @now)

      return deny("ExecutionAlreadyRecordedAsRunning") if
        health[:systems].any? do |system|
          system[:latest_status] == "Running"
        end

      return allow("ExplicitManualExecution") if
        @trigger == "Manual" && @force

      return allow("ReconciliationRequired") if
        health[:systems].any? do |system|
          system[:health] != "Healthy"
        end

      return allow("DiscoveryImportCompleted") if
        @trigger == "Discovery"

      due = health[:systems].any? do |system|
        system[:age_seconds].nil? ||
          system[:age_seconds] >= SCHEDULE_INTERVAL.to_i
      end

      if due
        allow("ReconciliationIntervalElapsed")
      else
        deny("InventoryAlreadyFresh")
      end
    end

    private

    def allow(reason)
      {
        eligible: true,
        reason: reason,
        trigger: @trigger
      }
    end

    def deny(reason)
      {
        eligible: false,
        reason: reason,
        trigger: @trigger
      }
    end
  end
end
