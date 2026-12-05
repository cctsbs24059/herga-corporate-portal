# frozen_string_literal: true

class GrcRiskControl < ApplicationRecord
  COVERAGES = %w[Primary Supporting Compensating].freeze
  STATUSES = %w[Proposed Approved Withdrawn].freeze

  belongs_to :grc_risk
  belongs_to :grc_control
  belongs_to :mapped_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  validates :grc_control_id, uniqueness: { scope: :grc_risk_id }
  validates :coverage, inclusion: { in: COVERAGES }
  validates :status, inclusion: { in: STATUSES }

  validates :rationale, presence: true,
    length: { minimum: 10, maximum: 20_000 }

  validate :approval_evidence

  before_destroy do
    errors.add(:base, "Mappings must be withdrawn, not deleted")
    throw :abort
  end

  scope :approved, -> { where(status: "Approved") }

  private

  def approval_evidence
    return unless status == "Approved"

    if approved_by_id.blank? || approved_at.blank?
      errors.add(:status, "requires approval evidence")
    end

    if approved_by_id == mapped_by_id
      errors.add(:approved_by, "must be independent")
    end
  end
end
