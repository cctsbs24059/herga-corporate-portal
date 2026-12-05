# frozen_string_literal: true

class GrcRiskAppetite < ApplicationRecord
  belongs_to :grc_risk_category
  belongs_to :approved_by, class_name: "User", optional: true

  validates :status, inclusion: {
    in: %w[Draft Approved Retired]
  }

  validates :appetite_score, :tolerance_score,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 1,
              less_than_or_equal_to: 25
            }

  validates :rationale, presence: true

  validates :approved_by, :approved_at,
            presence: true, if: -> { status == "Approved" }

  validate :threshold_order

  def exposure(score)
    return "NotApproved" unless status == "Approved"
    return "AboveTolerance" if score > tolerance_score
    return "AboveAppetite" if score > appetite_score

    "WithinAppetite"
  end

  private

  def threshold_order
    return if appetite_score.nil? || tolerance_score.nil?

    if tolerance_score < appetite_score
      errors.add(:tolerance_score, "cannot be below appetite")
    end
  end
end
