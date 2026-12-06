class EnterpriseMonitoringCollector < ApplicationRecord
  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :enterprise_collector_targets,
           dependent: :restrict_with_exception

  has_many :enterprise_collection_executions,
           dependent: :restrict_with_exception

  validates :code, uniqueness: true,
    format: { with: /\A[A-Z0-9_-]{1,80}\z/ }

  validates :name, presence: true, length: { maximum: 200 }

  validates :platform,
    inclusion: { in: EnterpriseTelemetrySample::PLATFORMS }

  validates :secret_env_key,
    format: { with: /\AHERGA_MONITORING_KEY_[A-Z0-9_]{1,80}\z/ }

  validates :secret_env_key, uniqueness: true

  before_destroy { throw :abort }
end
