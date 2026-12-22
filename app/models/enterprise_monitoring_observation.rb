class EnterpriseMonitoringObservation < ApplicationRecord
  STATUSES = %w[Healthy Degraded Unavailable Unknown].freeze

  belongs_to :enterprise_monitoring_target

  validates :source_system, :observed_at, presence: true

  validates :source_record_id,
            numericality: {
              only_integer: true,
              greater_than: 0
            },
            uniqueness: {
              scope: [ :enterprise_monitoring_target_id, :source_system ]
            }

  validates :health_status, inclusion: { in: STATUSES }

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }
end
