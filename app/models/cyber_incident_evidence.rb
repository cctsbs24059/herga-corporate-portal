class CyberIncidentEvidence < ApplicationRecord
  CATEGORIES = %w[
    Detection Investigation Containment
    Eradication Recovery PostIncidentReview
    ClosureVerification
  ].freeze

  belongs_to :cyber_incident
  belongs_to :recorded_by, class_name: "User"

  validates :category, inclusion: { in: CATEGORIES }
  validates :title, presence: true, length: { maximum: 250 }
  validates :content, length: { in: 10..20_000 }
  validates :recorded_at, presence: true

  validates :content_sha256,
    format: { with: /\A[a-f0-9]{64}\z/ }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
