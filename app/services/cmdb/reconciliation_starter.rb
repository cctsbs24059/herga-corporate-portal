module Cmdb
  class ReconciliationStarter
    def self.call(trigger: "Manual", force: false)
      decision = ReconciliationPolicy.call(
        trigger: trigger,
        force: force
      )

      return {
        status: "Skipped",
        reason: decision.fetch(:reason)
      } unless decision.fetch(:eligible)

      job = CmdbReconciliationJob.perform_later(
        trigger: trigger,
        force: force
      )

      unless job && job.successfully_enqueued?
        raise "CMDB reconciliation job could not be enqueued"
      end

      {
        status: "Enqueued",
        trigger: trigger,
        job_id: job.job_id,
        provider_job_id: job.provider_job_id,
        queue_name: job.queue_name
      }
    end
  end
end
