class EnterpriseGovernanceClosure < ApplicationRecord
  belongs_to :enterprise_implementation_review
  belongs_to :change_request, optional: true
  belongs_to :enterprise_release, optional: true
  belongs_to :closed_by, class_name: "User"

  validates :operational_outcome,
    inclusion: { in: %w[Implemented Deployed RolledBack] }

  validates :rationale, presence: true,
    length: { minimum: 10, maximum: 20000 }

  validates :closed_at, presence: true

  validate :validate_closure_evidence

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def validate_closure_evidence
    subject = change_request || enterprise_release
    review = enterprise_implementation_review

    unless [ change_request, enterprise_release ].compact.size == 1
      errors.add(:base, "Exactly one closure subject is required")
      return
    end

    return unless review && subject

    unless review.change_request_id == change_request_id &&
           review.enterprise_release_id == enterprise_release_id
      errors.add(:base, "Review subject does not match closure subject")
    end

    unless review.operational_outcome == operational_outcome &&
           subject.status == operational_outcome
      errors.add(:base, "Review outcome is no longer current")
    end

    owner_id = change_request ?
      change_request.requested_by_id :
      enterprise_release.owner_id

    if [ review.reviewed_by_id, owner_id ].include?(closed_by_id)
      errors.add(:closed_by, "must be independent")
    end
  end

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Governance closure records are immutable"
  end
end
