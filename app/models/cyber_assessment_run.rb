class CyberAssessmentRun < ApplicationRecord
  belongs_to :cyber_scanner
  belongs_to :imported_by, class_name: "User"

  has_many :cyber_security_observations,
           dependent: :restrict_with_exception
  has_many :cyber_assessment_events,
           dependent: :restrict_with_exception

  validates :execution_id, presence: true,
            length: { maximum: 200 },
            uniqueness: { scope: :cyber_scanner_id }

  validates :source_sha256,
            format: { with: /\A[0-9a-f]{64}\z/ },
            uniqueness: { scope: :cyber_scanner_id }

  validates :status, inclusion: {
    in: %w[Imported Partial]
  }

  validates :assessed_at, :imported_at, presence: true

  validates :observation_count,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            }

  scope :recent, -> {
    order(imported_at: :desc, id: :desc)
  }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
