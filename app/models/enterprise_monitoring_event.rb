class EnterpriseMonitoringEvent < ApplicationRecord
  belongs_to :enterprise_monitoring_profile
  belongs_to :enterprise_monitoring_target, optional: true
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true
  validates :rationale, length: { in: 10..20_000 }

  validate do
    if enterprise_monitoring_target &&
       enterprise_monitoring_target.enterprise_monitoring_profile_id !=
         enterprise_monitoring_profile_id
      errors.add(:enterprise_monitoring_target, "Profile mismatch")
    end
  end

  before_update { raise ActiveRecord::ReadOnlyRecord }
  before_destroy { raise ActiveRecord::ReadOnlyRecord }
end
