class ChangeApprovalDecision < ApplicationRecord
  belongs_to :change_request
  belongs_to :change_risk_assessment
  belongs_to :decided_by, class_name: "User"

  validates :decided_by_id,
    uniqueness: { scope: :change_request_id }

  validates :decision,
    inclusion: { in: %w[Approve Reject] }

  validates :rationale,
    presence: true,
    length: { minimum: 10, maximum: 2000 }

  validates :decided_at, presence: true

  validate :independent_decision
  validate :matching_assessment

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def independent_decision
    if change_request &&
       change_request.requested_by_id == decided_by_id
      errors.add(:decided_by, "must be independent of requester")
    end
  end

  def matching_assessment
    if change_risk_assessment &&
       change_risk_assessment.change_request_id != change_request_id
      errors.add(:change_risk_assessment, "does not match change")
    end
  end

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Change approval decisions are append-only"
  end
end
