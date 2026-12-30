class CmdbReconciliationJob < ApplicationJob
  queue_as :default

  class ReconciliationIncomplete < StandardError; end

  def perform(trigger: "Scheduled", force: false)
    decision = Cmdb::ReconciliationPolicy.call(
      trigger: trigger,
      force: force
    )

    unless decision.fetch(:eligible)
      Rails.logger.info(
        "[CMDB] Reconciliation skipped: " \
        "#{decision.fetch(:reason)}"
      )

      return {
        status: "Skipped",
        reason: decision.fetch(:reason)
      }
    end

    Rails.logger.info(
      "[CMDB] Background reconciliation started; " \
      "trigger=#{trigger}"
    )

    result = Cmdb::Reconciler.call(dry_run: false)

    if result.fetch(:records_failed).positive?
      Rails.logger.error(
        "[CMDB] Reconciliation incomplete; " \
        "failed_records=#{result.fetch(:records_failed)}"
      )

      raise ReconciliationIncomplete,
            "One or more discovery records failed reconciliation"
    end

    Rails.logger.info(
      "[CMDB] Background reconciliation completed; " \
      "examined=#{result.fetch(:records_examined)}; " \
      "created=#{result.fetch(:records_created)}; " \
      "updated=#{result.fetch(:records_updated)}"
    )

    {
      status: "Successful",
      trigger: trigger,
      records_examined: result.fetch(:records_examined),
      records_created: result.fetch(:records_created),
      records_updated: result.fetch(:records_updated),
      records_failed: result.fetch(:records_failed)
    }

  rescue StandardError => error
    Rails.logger.error(
      "[CMDB] Background reconciliation failed; " \
      "error_class=#{error.class.name}"
    )

    raise
  end
end
