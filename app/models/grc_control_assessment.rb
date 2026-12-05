# frozen_string_literal: true

class GrcControlAssessment < ApplicationRecord
  DESIGN_RESULTS = %w[
    Adequate PartiallyAdequate Inadequate NotAssessed
  ].freeze

  IMPLEMENTATION_RESULTS = %w[
    Implemented PartiallyImplemented NotImplemented NotVerified
  ].freeze

  belongs_to :grc_control
  belongs_to :assessed_by, class_name: "User"

  validates :design_adequacy, inclusion: { in: DESIGN_RESULTS }

  validates :implementation_status,
    inclusion: { in: IMPLEMENTATION_RESULTS }

  validates :rationale, :evidence, :limitations,
    presence: true,
    length: { minimum: 10, maximum: 20_000 }

  validates :assessed_at, presence: true

  scope :recent, -> { order(assessed_at: :desc, id: :desc) }

  before_update :immutable
  before_destroy :immutable

  private

  def immutable
    errors.add(:base, "Assessment history is immutable")
    throw :abort
  end
end
