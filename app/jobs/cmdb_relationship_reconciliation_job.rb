class CmdbRelationshipReconciliationJob < ApplicationJob
  queue_as :default

  def perform
    result = Cmdb::RelationshipReconciler.call(
      dry_run: false
    )

    Rails.logger.info(
      "[CMDB] Relationship reconciliation completed; " \
      "candidates=#{result.fetch(:candidates)}; " \
      "created=#{result.fetch(:created)}; " \
      "updated=#{result.fetch(:updated)}; " \
      "exceptions=#{result.fetch(:exceptions).size}"
    )

    result.except(:exceptions)
  end
end
