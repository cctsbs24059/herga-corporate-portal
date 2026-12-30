class GrcRemediationAction < ApplicationRecord
  belongs_to :grc_finding
  belongs_to :assigned_to, class_name: "User"
  belongs_to :created_by, class_name: "User"

  validates :description, :success_criteria,
    presence: true, length: { minimum: 10, maximum: 20_000 }

  validates :status, inclusion: { in: %w[Open Completed] }
  validates :due_at, presence: true

  validate :completion_requirements
  validate :completed_immutable, on: :update

  scope :outstanding, -> { where(status: "Open") }

  before_destroy { throw :abort }

  private

  def completion_requirements
    return unless status == "Completed"

    if completed_at.blank? || completion_evidence.to_s.length < 10
      errors.add(:status, "requires completion evidence")
    end
  end

  def completed_immutable
    if status_in_database == "Completed" && changed?
      errors.add(:base, "Completed remediation evidence is immutable")
    end
  end
end
