class EnterpriseAlertRule < ApplicationRecord
  OPERATORS = %w[GreaterThan GreaterOrEqual LessThan LessOrEqual].freeze
  SEVERITIES = %w[Low Medium High Critical].freeze

  belongs_to :enterprise_monitoring_target
  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :enterprise_monitoring_alerts,
           dependent: :restrict_with_exception

  validates :name, presence: true, length: { maximum: 200 }
  validates :operator, inclusion: { in: OPERATORS }
  validates :severity, inclusion: { in: SEVERITIES }

  validates :threshold,
    numericality: { greater_than_or_equal_to: 0, less_than: 10**18 }

  validates :consecutive_breaches, :consecutive_recoveries,
    numericality: { only_integer: true, in: 1..20 }

  validates :maximum_age_seconds,
    numericality: { only_integer: true, in: 60..86400 }

  validates :dimension, length: { maximum: 200 }

  validate :metric_contract

  before_destroy { throw :abort }

  def breached?(value)
    case operator
    when "GreaterThan" then value > threshold
    when "GreaterOrEqual" then value >= threshold
    when "LessThan" then value < threshold
    when "LessOrEqual" then value <= threshold
    else false
    end
  end

  private

  def metric_contract
    catalogue = EnterpriseMonitoring::TelemetryIngestion::METRICS

    unit = catalogue.fetch(platform, {})[metric_name]

    if unit.nil?
      errors.add(:metric_name, "is not supported for this platform")
      return
    end

    if unit == "percent" && threshold && threshold > 100
      errors.add(:threshold, "cannot exceed 100 percent")
    end

    if EnterpriseMonitoring::TelemetryIngestion::DIMENSION_REQUIRED
        .include?(metric_name) && dimension.blank?

      errors.add(:dimension, "is required for this metric")
    end
  end
end
