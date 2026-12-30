class EnterpriseMonitoringTarget < ApplicationRecord
  belongs_to :enterprise_monitoring_profile
  belongs_to :cmdb_configuration_item
  belongs_to :authorised_by, class_name: "User"

  has_many :enterprise_telemetry_samples,
           dependent: :restrict_with_exception

  has_many :enterprise_monitoring_observations,
           dependent: :restrict_with_exception

  has_many :enterprise_monitoring_events,
           dependent: :restrict_with_exception

  validates :cmdb_configuration_item_id,
            uniqueness: { scope: :enterprise_monitoring_profile_id }

  validates :rationale, length: { in: 10..20_000 }

  scope :active, -> { where(active: true) }

  before_destroy { throw :abort }

  def latest_observation
    enterprise_monitoring_observations
      .order(observed_at: :desc, id: :desc).first
  end
end
