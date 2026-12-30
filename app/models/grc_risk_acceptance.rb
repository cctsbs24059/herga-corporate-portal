# frozen_string_literal: true

class GrcRiskAcceptance < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :grc_risk_assessment
  belongs_to :grc_risk_authority
  belongs_to :decided_by, class_name: "User"

  validates :decision, inclusion: {
    in: %w[Accepted Rejected]
  }

  validates :rationale, presence: true,
            length: { minimum: 10, maximum: 20_000 }

  validates :decided_at, presence: true

  validate :decision_integrity, on: :create

  private

  def decision_integrity
    return unless grc_risk && grc_risk_assessment &&
                  grc_risk_authority && decided_at

    unless grc_risk_assessment.grc_risk_id == grc_risk_id
      errors.add(:grc_risk_assessment, "belongs to another risk")
    end

    unless grc_risk.latest_assessment&.id == grc_risk_assessment_id
      errors.add(:grc_risk_assessment, "must be the latest assessment")
    end

    if [ grc_risk.owner_id,
        grc_risk.registered_by_id,
        grc_risk_assessment.assessed_by_id ].include?(decided_by_id)
      errors.add(:decided_by, "must be independent")
    end

    unless grc_risk_authority.user_id == decided_by_id &&
           grc_risk_authority.permits?(
             grc_risk_assessment.residual_score,
             now: decided_at
           )
      errors.add(:grc_risk_authority, "insufficient delegated authority")
    end

    if decision == "Accepted" &&
       (expires_at.nil? || expires_at <= decided_at)
      errors.add(:expires_at, "must follow decision time")
    end

    if decision == "Accepted" &&
       expires_at.present? &&
       grc_risk_authority.valid_until.present? &&
       expires_at > grc_risk_authority.valid_until
      errors.add(:expires_at, "exceeds delegated authority validity")
    end
  end

  before_update :prevent_modification
  before_destroy :prevent_modification

  private

  def prevent_modification
    errors.add(:base, "Historical GRC records are immutable")
    throw :abort
  end
end
