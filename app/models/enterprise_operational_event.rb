class EnterpriseOperationalEvent < ApplicationRecord
  SEVERITIES = %w[Informational Warning Error Critical].freeze

  belongs_to :enterprise_collection_execution
  belongs_to :enterprise_monitoring_target

  validates :source_event_id, :source, :category,
    presence: true, length: { maximum: 200 }

  validates :severity, inclusion: { in: SEVERITIES }

  validates :message, presence: true,
    length: { maximum: 10000 }

  validates :occurred_at, presence: true

  validates :fingerprint,
    format: { with: /\A[0-9a-f]{64}\z/ }

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }
end
