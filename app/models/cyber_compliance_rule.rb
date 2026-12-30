class CyberComplianceRule < ApplicationRecord
  belongs_to :cyber_security_baseline

  has_many :cyber_compliance_results,
    dependent: :restrict_with_exception

  validates :code, presence: true,
    format: { with: /\A[A-Z0-9][A-Z0-9_-]{0,79}\z/ },
    uniqueness: { scope: :cyber_security_baseline_id }

  validates :title, presence: true,
    length: { maximum: 200 }

  validates :resource_type, inclusion: {
    in: InfrastructureConfigurationResource::RESOURCE_TYPES
  }

  validates :property_path, presence: true,
    format: { with: /\A[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*\z/ },
    length: { maximum: 255 }

  validates :operator, inclusion: {
    in: %w[Equals NotEquals]
  }

  validates :severity, inclusion: {
    in: %w[Low Medium High Critical]
  }

  validates :maximum_age_days, numericality: {
    only_integer: true,
    greater_than_or_equal_to: 1,
    less_than_or_equal_to: 365
  }

  validates :remediation_guidance,
    length: { in: 10..20_000 }

  validate :draft_baseline
  validate :scalar_expected_value

  before_update { throw :abort }
  before_destroy { throw :abort }

  private

  def draft_baseline
    unless cyber_security_baseline&.status == "Draft"
      errors.add(:cyber_security_baseline, "must be Draft")
    end
  end

  def scalar_expected_value
    unless [ String, Integer, Float, TrueClass, FalseClass ]
      .any? { |type| expected_value.is_a?(type) }
      errors.add(:expected_value, "must be a JSON scalar")
    end
  end
end
