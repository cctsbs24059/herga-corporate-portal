class ItsmTicket < ApplicationRecord

  after_create :enrol_service_level_objectives

  def enrol_service_level_objectives
    Itsm::SlaEnrolment.call(ticket: self)
  end

  private :enrol_service_level_objectives

  TYPES = %w[Incident ServiceRequest Problem].freeze

  STATUSES = %w[
    New Assigned InProgress Pending Resolved Closed Cancelled
  ].freeze

  LEVELS = %w[High Medium Low].freeze
  PRIORITIES = %w[P1 P2 P3 P4 P5].freeze

  belongs_to :requested_by, class_name: "User"
  belongs_to :opened_by, class_name: "User"
  belongs_to :assigned_to, class_name: "User", optional: true

  belongs_to :itsm_category, optional: true
  belongs_to :itsm_assignment_group, optional: true
  belongs_to :cmdb_business_service, optional: true

  has_one :itsm_incident, dependent: :restrict_with_exception
  has_one :itsm_service_request, dependent: :restrict_with_exception
  has_one :itsm_problem, dependent: :restrict_with_exception

  has_many :itsm_ticket_comments, dependent: :restrict_with_exception
  has_many :itsm_ticket_events, dependent: :restrict_with_exception
  has_many :itsm_ticket_assignments, dependent: :restrict_with_exception
  has_many :itsm_ticket_cis, dependent: :restrict_with_exception
  has_many :itsm_sla_measurements, dependent: :restrict_with_exception

  has_many :cmdb_configuration_items, through: :itsm_ticket_cis

  validates :ticket_number, :short_description,
            :description, :opened_at, presence: true

  validates :ticket_number, uniqueness: true
  validates :ticket_type, inclusion: { in: TYPES }
  validates :status, inclusion: { in: STATUSES }
  validates :impact, :urgency, inclusion: { in: LEVELS }
  validates :priority, inclusion: { in: PRIORITIES }

  validates :short_description, length: { maximum: 200 }

  validate :category_matches_type
  validate :valid_assignment
  validate :valid_chronology

  before_validation :set_identity, on: :create
  before_validation :calculate_priority

  scope :open_tickets, -> {
    where.not(status: %w[Closed Cancelled])
  }

  scope :recent, -> { order(opened_at: :desc) }

  private

  def set_identity
    prefix = {
      "Incident" => "INC",
      "ServiceRequest" => "REQ",
      "Problem" => "PRB"
    }[ticket_type]

    self.ticket_number ||= "#{prefix}-#{SecureRandom.uuid.upcase}" if prefix
    self.opened_at ||= Time.current
  end

  def calculate_priority
    self.priority = Itsm::PriorityMatrix.call(
      impact: impact,
      urgency: urgency
    ) if LEVELS.include?(impact) && LEVELS.include?(urgency)
  end

  def category_matches_type
    return unless itsm_category

    if itsm_category.ticket_type != ticket_type
      errors.add(:itsm_category, "does not match ticket type")
    end
  end

  def valid_assignment
    return unless assigned_to_id

    unless itsm_assignment_group_id &&
           ItsmGroupMembership.exists?(
             itsm_assignment_group_id: itsm_assignment_group_id,
             user_id: assigned_to_id,
             active: true
           )
      errors.add(:assigned_to, "must belong to the assignment group")
    end
  end

  def valid_chronology
    if resolved_at && opened_at && resolved_at < opened_at
      errors.add(:resolved_at, "cannot precede opening")
    end

    if closed_at && opened_at && closed_at < opened_at
      errors.add(:closed_at, "cannot precede opening")
    end

    if closed_at && resolved_at && closed_at < resolved_at
      errors.add(:closed_at, "cannot precede resolution")
    end
  end
end
