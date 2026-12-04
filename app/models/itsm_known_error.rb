class ItsmKnownError < ApplicationRecord
  STATUSES = %w[Draft Published Retired].freeze

  belongs_to :itsm_problem
  belongs_to :published_by, class_name: "User", optional: true

  validates :title, :description, :workaround, presence: true
  validates :status, inclusion: { in: STATUSES }

  validate :publication_evidence

  private

  def publication_evidence
    return unless status == "Published"

    errors.add(:published_by, "is required") unless published_by
    errors.add(:published_at, "is required") unless published_at
  end
end
