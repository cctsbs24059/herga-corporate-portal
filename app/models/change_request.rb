class ChangeRequest < ApplicationRecord

  belongs_to :change_maintenance_window, optional: true

  has_many :change_implementation_records,
    dependent: :restrict_with_exception

  TYPES = %w[Standard Normal Emergency].freeze

  STATUSES = %w[
    Draft Submitted UnderReview Authorised Rejected Cancelled
   Scheduled Implementing Implemented Failed RolledBack].freeze

  RISK_LEVELS = %w[
    Unassessed Low Medium High Critical
  ].freeze

  belongs_to :requested_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true
  belongs_to :cmdb_business_service, optional: true

  has_one :change_plan, dependent: :restrict_with_exception

  has_one :change_risk_assessment,
    dependent: :restrict_with_exception

  has_many :change_approval_decisions,
    dependent: :restrict_with_exception


  has_many :change_configuration_items,
    dependent: :restrict_with_exception

  has_many :change_ticket_links,
    dependent: :restrict_with_exception

  has_many :change_events,
    dependent: :restrict_with_exception

  has_many :cmdb_configuration_items,
    through: :change_configuration_items

  has_many :itsm_tickets, through: :change_ticket_links

  validates :change_number, :title, :description, presence: true
  validates :change_number, uniqueness: true
  validates :title, length: { maximum: 200 }
  validates :description, length: { maximum: 20_000 }

  validates :change_type, inclusion: { in: TYPES }
  validates :status, inclusion: { in: STATUSES }
  validates :risk_level, inclusion: { in: RISK_LEVELS }

  validate :independent_approval
  validate :valid_window

  before_validation :generate_identity, on: :create

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  private

  def generate_identity
    self.change_number ||= "CHG-#{SecureRandom.uuid.upcase}"
  end

  def independent_approval
    if approved_by_id && approved_by_id == requested_by_id
      errors.add(:approved_by, "must be independent of requester")
    end

    if status == "Authorised" && (!approved_by_id || !approved_at)
      errors.add(:status, "requires approval evidence")
    end
  end

  def valid_window
    if planned_end_at &&
       (!planned_start_at || planned_end_at <= planned_start_at)
      errors.add(:planned_end_at, "must follow planned start")
    end
  end
end
