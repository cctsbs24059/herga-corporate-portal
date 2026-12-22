class CyberIncident < ApplicationRecord
  STATUSES = %w[
    Reported Triaged Investigating Contained
    Eradicated Recovered UnderReview Closed
  ].freeze

  SEVERITIES = %w[Low Medium High Critical].freeze

  CATEGORIES = %w[
    Malware Ransomware Phishing UnauthorisedAccess
    DataExposure DenialOfService CredentialCompromise
    ConfigurationCompromise InsiderThreat Other
  ].freeze

  belongs_to :registered_by, class_name: "User"
  belongs_to :owner, class_name: "User"
  belongs_to :closed_by, class_name: "User", optional: true

  has_many :cyber_incident_events,
    dependent: :restrict_with_exception

  has_many :cyber_incident_evidences,
    dependent: :restrict_with_exception

  has_many :cyber_incident_links,
    dependent: :restrict_with_exception

  validates :incident_number, presence: true, uniqueness: true
  validates :title, presence: true, length: { maximum: 250 }

  validates :description, :business_impact,
    length: { in: 10..20_000 }

  validates :category, inclusion: { in: CATEGORIES }
  validates :severity, inclusion: { in: SEVERITIES }
  validates :status, inclusion: { in: STATUSES }
  validates :detected_at, :reported_at, presence: true

  validate :valid_chronology

  before_validation :assign_identity, on: :create
  before_destroy { throw :abort }

  scope :open, -> { where.not(status: "Closed") }
  scope :recent, -> { order(reported_at: :desc, id: :desc) }

  private

  def assign_identity
    self.incident_number ||= "SEC-#{SecureRandom.uuid.upcase}"
    self.reported_at ||= Time.current
  end

  def valid_chronology
    if detected_at && reported_at && detected_at > reported_at
      errors.add(:detected_at, "cannot follow reporting time")
    end

    if status == "Closed"
      if closed_at.blank? || closed_by_id.blank? ||
         [ owner_id, registered_by_id ].include?(closed_by_id)
        errors.add(:closed_by, "independent closure required")
      end
    elsif closed_at.present? || closed_by_id.present?
      errors.add(:status, "invalid closure metadata")
    end
  end
end
