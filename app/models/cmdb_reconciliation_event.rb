class CmdbReconciliationEvent < ApplicationRecord
  SEVERITIES = %w[
    Information Warning Error
  ].freeze

  belongs_to :cmdb_reconciliation_run

  belongs_to :cmdb_configuration_item,
             optional: true

  validates :event_type, :message, :occurred_at,
            presence: true

  validates :severity,
            inclusion: { in: SEVERITIES }

  validates :source_record_id,
            numericality: {
              only_integer: true,
              greater_than: 0
            },
            allow_nil: true

  scope :recent, -> {
    order(occurred_at: :desc, id: :desc)
  }
end
