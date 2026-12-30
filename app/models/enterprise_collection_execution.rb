class EnterpriseCollectionExecution < ApplicationRecord
  belongs_to :enterprise_monitoring_collector
  belongs_to :enterprise_monitoring_target
  belongs_to :submitted_by, class_name: "User"

  has_many :enterprise_operational_events,
           dependent: :restrict_with_exception

  validates :execution_id,
    format: { with: /\A[A-Za-z0-9_.:-]{1,100}\z/ }

  validates :source_sha256,
    format: { with: /\A[0-9a-f]{64}\z/ }

  validates :observed_at, :received_at, presence: true

  validates :sample_count, :event_count,
    numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }
end
