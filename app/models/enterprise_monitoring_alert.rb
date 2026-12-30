class EnterpriseMonitoringAlert < ApplicationRecord
  belongs_to :enterprise_alert_rule
  belongs_to :acknowledged_by, class_name: "User", optional: true

  validates :status,
    inclusion: { in: %w[Active Acknowledged Resolved] }

  validates :severity,
    inclusion: { in: EnterpriseAlertRule::SEVERITIES }

  validates :first_detected_at, :last_observed_at, presence: true

  scope :open, -> { where(status: %w[Active Acknowledged]) }

  before_destroy { throw :abort }
end
