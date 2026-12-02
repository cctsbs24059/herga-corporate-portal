class CmdbReconciliationRun < ApplicationRecord
  STATUSES = %w[
    Pending Running Successful Partial Failed Cancelled
  ].freeze

  TRIGGER_TYPES = %w[Manual Scheduled System].freeze

  COUNTERS = %i[
    records_examined records_created records_updated
    records_unchanged records_skipped records_failed
  ].freeze

  belongs_to :initiated_by,
             class_name: "User",
             optional: true

  has_many :cmdb_reconciliation_events,
           dependent: :restrict_with_exception

  has_many :cmdb_source_references,
           foreign_key: :last_reconciliation_run_id,
           dependent: :restrict_with_exception

  validates :execution_identifier,
            presence: true,
            uniqueness: true

  validates :source_system,
            inclusion: {
              in: CmdbSourceReference::SOURCE_RECORD_TYPES.keys
            }

  validates :status,
            inclusion: { in: STATUSES }

  validates :trigger_type,
            inclusion: { in: TRIGGER_TYPES }

  validates(*COUNTERS,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            })

  validate :valid_execution_chronology

  scope :active_runs, -> {
    where(status: %w[Pending Running])
  }

  scope :recent, -> {
    order(created_at: :desc, id: :desc)
  }

  private

  def valid_execution_chronology
    return unless started_at && completed_at

    if completed_at < started_at
      errors.add(:completed_at, "precedes execution start")
    end
  end
end
