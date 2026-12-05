# frozen_string_literal: true

class GrcRiskAssessment < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :assessed_by, class_name: "User"

  has_many :grc_risk_acceptances, dependent: :restrict_with_error

  before_validation :calculate_scores, on: :create

  validates :inherent_likelihood, :inherent_impact,
            :residual_likelihood, :residual_impact,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 1,
              less_than_or_equal_to: 5
            }

  validates :rationale, :existing_controls, :evidence,
            presence: true, length: { maximum: 20_000 }

  validates :assessed_at, presence: true

  def self.classify(score)
    case score
    when 1..4 then "Low"
    when 5..11 then "Medium"
    when 12..19 then "High"
    when 20..25 then "Critical"
    else
      raise ArgumentError, "Invalid risk score"
    end
  end

  private

  def calculate_scores
    %w[inherent residual].each do |prefix|
      likelihood = public_send("#{prefix}_likelihood")
      impact = public_send("#{prefix}_impact")

      next unless (1..5).cover?(likelihood) &&
                  (1..5).cover?(impact)

      score = likelihood * impact

      public_send("#{prefix}_score=", score)
      public_send("#{prefix}_level=", self.class.classify(score))
    end

    self.assessed_at ||= Time.current
  end

  before_update :prevent_modification
  before_destroy :prevent_modification

  private

  def prevent_modification
    errors.add(:base, "Historical GRC records are immutable")
    throw :abort
  end

end
