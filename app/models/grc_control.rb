# frozen_string_literal: true

class GrcControl < ApplicationRecord
  NATURES = %w[Preventive Detective Corrective].freeze
  METHODS = %w[Manual Automated Hybrid].freeze

  FREQUENCIES = %w[
    Continuous Daily Weekly Monthly Quarterly Annually EventDriven
  ].freeze

  STATUSES = %w[Draft Active Suspended Retired].freeze

  belongs_to :owner, class_name: "User"
  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :grc_risk_controls, dependent: :restrict_with_exception
  has_many :grc_risks, through: :grc_risk_controls

  has_many :grc_control_assessments,
    dependent: :restrict_with_exception

  has_many :grc_control_events,
    dependent: :restrict_with_exception

  before_validation :assign_control_number, on: :create
  before_destroy :prevent_destruction

  validates :control_number, presence: true, uniqueness: true
  validates :name, presence: true, length: { maximum: 200 }

  validates :description, :objective,
    :execution_procedure, :evidence_requirements,
    presence: true,
    length: { minimum: 10, maximum: 20_000 }

  validates :control_nature, inclusion: { in: NATURES }
  validates :execution_method, inclusion: { in: METHODS }
  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :status, inclusion: { in: STATUSES }

  validate :activation_evidence
  validate :retirement_evidence
  validate :retired_control_immutable, on: :update

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :active, -> { where(status: "Active") }

  def latest_assessment
    grc_control_assessments.order(
      assessed_at: :desc, id: :desc
    ).first
  end

  def design_ready?
    assessment = latest_assessment

    assessment.present? &&
      assessment.design_adequacy == "Adequate" &&
      assessment.implementation_status == "Implemented"
  end

  private

  def assign_control_number
    self.control_number ||= "CTL-#{SecureRandom.uuid.upcase}"
  end

  def activation_evidence
    return unless status == "Active"

    if approved_by_id.blank? || approved_at.blank? ||
       next_review_at.blank?
      errors.add(:status, "requires approval and review evidence")
    end

    if [ owner_id, registered_by_id ].include?(approved_by_id)
      errors.add(:approved_by, "must be independent")
    end
  end

  def retirement_evidence
    if status == "Retired" && retired_at.blank?
      errors.add(:retired_at, "is required")
    end
  end

  def retired_control_immutable
    if status_in_database == "Retired" && changed?
      errors.add(:base, "Retired controls are immutable")
    end
  end

  def prevent_destruction
    errors.add(:base, "Controls must be retired, not deleted")
    throw :abort
  end
end
