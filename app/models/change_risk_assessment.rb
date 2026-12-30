class ChangeRiskAssessment < ApplicationRecord
  belongs_to :change_request
  belongs_to :assessed_by, class_name: "User"

  has_many :change_approval_decisions,
    dependent: :restrict_with_exception

  validates :change_request_id, uniqueness: true

  validates :likelihood, :impact,
    numericality: {
      only_integer: true,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 5
    }

  validates :score,
    numericality: {
      only_integer: true,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: 25
    }

  validates :risk_level,
    inclusion: { in: %w[Low Medium High Critical] }

  validates :rationale, :mitigation,
    presence: true,
    length: { minimum: 10, maximum: 2000 }

  validates :assessed_at, presence: true

  def required_approvals
    score >= 12 ? 2 : 1
  end
end
