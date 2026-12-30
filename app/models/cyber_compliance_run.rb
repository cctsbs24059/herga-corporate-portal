class CyberComplianceRun < ApplicationRecord
  belongs_to :cyber_security_baseline
  belongs_to :assessed_by, class_name: "User"

  has_many :cyber_compliance_results,
    dependent: :restrict_with_exception

  validates :assessed_at, presence: true
  validates :result_count, numericality: {
    only_integer: true, greater_than_or_equal_to: 0
  }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
