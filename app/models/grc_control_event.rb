# frozen_string_literal: true

class GrcControlEvent < ApplicationRecord
  belongs_to :grc_control
  belongs_to :actor, class_name: "User"

  validates :action, :rationale, :occurred_at, presence: true

  scope :recent, -> { order(occurred_at: :desc, id: :desc) }

  before_update :immutable
  before_destroy :immutable

  private

  def immutable
    errors.add(:base, "Control audit history is immutable")
    throw :abort
  end
end
