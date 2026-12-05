# frozen_string_literal: true

class GrcRiskEvent < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :actor, class_name: "User"

  validates :action, :rationale, :occurred_at,
            presence: true

  scope :recent, -> { order(occurred_at: :desc, id: :desc) }

  before_update :prevent_modification
  before_destroy :prevent_modification

  private

  def prevent_modification
    errors.add(:base, "Historical GRC records are immutable")
    throw :abort
  end

end
