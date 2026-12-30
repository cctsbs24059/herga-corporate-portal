class EnterpriseTelemetrySample < ApplicationRecord
  PLATFORMS = %w[Windows Linux HyperV Network].freeze

  belongs_to :enterprise_monitoring_target
  belongs_to :imported_by, class_name: "User"

  validates :platform, inclusion: { in: PLATFORMS }

  validates :collector_code, presence: true,
            length: { maximum: 80 }

  validates :execution_id, presence: true,
            length: { maximum: 100 }

  validates :metric_name, presence: true,
            length: { maximum: 100 }

  validates :dimension, length: { maximum: 200 }

  validates :unit, :observed_at, presence: true

  validates :metric_value,
            numericality: { greater_than_or_equal_to: 0 }

  validates :source_sha256,
            format: { with: /\A[0-9a-f]{64}\z/ }

  validates :metric_name, uniqueness: {
    scope: [
      :enterprise_monitoring_target_id,
      :collector_code,
      :execution_id,
      :dimension
    ]
  }

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }
end
