class GrcAssuranceReview < ApplicationRecord
  belongs_to :grc_control_test
  belongs_to :reviewed_by, class_name: "User"

  validates :grc_control_test_id, uniqueness: true
  validates :decision, inclusion: { in: %w[Approved Rejected] }
  validates :rationale, presence: true,
    length: { minimum: 10, maximum: 20_000 }
  validates :reviewed_at, presence: true

  validate :independent_reviewer

  before_update { throw :abort }
  before_destroy { throw :abort }

  private

  def independent_reviewer
    return unless grc_control_test

    if [
      grc_control_test.performed_by_id,
      grc_control_test.grc_control.owner_id
    ].include?(reviewed_by_id)
      errors.add(:reviewed_by, "must be independent")
    end
  end
end
