# frozen_string_literal: true

class GrcRiskAuthority < ApplicationRecord
  belongs_to :user
  belongs_to :configured_by, class_name: "User"

  has_many :grc_risk_acceptances, dependent: :restrict_with_error

  validates :maximum_score, numericality: {
    only_integer: true,
    greater_than_or_equal_to: 1,
    less_than_or_equal_to: 25
  }

  validates :rationale, :valid_until, presence: true

  validate :independent_configuration

  def permits?(score, now: Time.current)
    active? &&
      valid_until.present? &&
      valid_until > now &&
      score.is_a?(Integer) &&
      score.between?(1, maximum_score)
  end

  private

  def independent_configuration
    if user_id.present? && user_id == configured_by_id
      errors.add(:user, "cannot configure own authority")
    end
  end
end
