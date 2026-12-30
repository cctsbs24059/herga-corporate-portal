# frozen_string_literal: true

class GrcRisk < ApplicationRecord
  STATUSES = %w[
    Identified Assessed Treatment
    PendingAcceptance Accepted Closed
  ].freeze

  belongs_to :grc_risk_category
  belongs_to :owner, class_name: "User"
  belongs_to :registered_by, class_name: "User"

  has_many :grc_risk_assessments, dependent: :restrict_with_error
  has_many :grc_risk_treatments, dependent: :restrict_with_error
  has_many :grc_risk_acceptances, dependent: :restrict_with_error
  has_many :grc_risk_configuration_items, dependent: :restrict_with_error
  has_many :grc_risk_business_services, dependent: :restrict_with_error
  has_many :grc_risk_tickets, dependent: :restrict_with_error
  has_many :grc_risk_changes, dependent: :restrict_with_error
  has_many :grc_risk_events, dependent: :restrict_with_error

  before_validation :assign_identity, on: :create

  validates :risk_number, presence: true, uniqueness: true
  validates :title, presence: true, length: { maximum: 200 }
  validates :description, :cause, :consequence,
            presence: true, length: { maximum: 20_000 }
  validates :identified_at, presence: true
  validates :status, inclusion: { in: STATUSES }

  validate :closure_consistency

  scope :open, -> { where.not(status: "Closed") }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def latest_assessment
    grc_risk_assessments.order(assessed_at: :desc, id: :desc).first
  end

  def latest_acceptance
    grc_risk_acceptances.order(decided_at: :desc, id: :desc).first
  end

  def assessment_current?
    assessment = latest_assessment
    assessment.present? && status != "Identified" &&
      !grc_risk_treatments.where("updated_at > ?", assessment.assessed_at).exists? &&
      !grc_risk_events.where(action: %w[EnterpriseLinked ControlCoverageChanged AdverseControlAssurance])
        .where("occurred_at > ?", assessment.assessed_at).exists?
  end

  def acceptance_current?(now: Time.current)
    acceptance = latest_acceptance
    assessment = latest_assessment

    status == "Accepted" &&
      acceptance.present? &&
      assessment.present? &&
      acceptance.decision == "Accepted" &&
      acceptance.grc_risk_assessment_id == assessment.id &&
      acceptance.expires_at.present? &&
      acceptance.expires_at > now && assessment_current? &&
      acceptance.grc_risk_authority.permits?(assessment.residual_score, now: now)
  end

  private

  def assign_identity
    self.risk_number ||= "RSK-#{SecureRandom.uuid.upcase}"
    self.identified_at ||= Time.current
  end

  def closure_consistency
    if (status == "Closed") != closed_at.present?
      errors.add(:closed_at, "must agree with lifecycle status")
    end
  end
end
