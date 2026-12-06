class CyberFinding < ApplicationRecord
  STATUSES = %w[
    Identified Confirmed Remediation PendingRetest Closed
  ].freeze

  PRIORITIES = %w[Low Medium High Critical].freeze

  belongs_to :cyber_vulnerability
  belongs_to :cmdb_configuration_item
  belongs_to :owner, class_name: "User"
  belongs_to :registered_by, class_name: "User"

  has_many :cyber_finding_events,
           dependent: :restrict_with_exception

  has_many :cyber_verifications,
           dependent: :restrict_with_exception
  has_many :cyber_risk_exceptions,
           dependent: :restrict_with_exception
  has_many :cyber_finding_links,
           dependent: :restrict_with_exception

  def current_exception?(now: Time.current)
    status != "Closed" &&
      cyber_risk_exceptions.where(revoked_at: nil)
        .where("expires_at > ?", now).exists?
  end

  validates :finding_number, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :priority, inclusion: { in: PRIORITIES }

  validates :evidence, presence: true,
            length: { minimum: 10, maximum: 20_000 }

  validates :identified_at, :due_at, presence: true

  validates :cyber_vulnerability_id, uniqueness: {
    scope: :cmdb_configuration_item_id
  }

  scope :open, -> { where.not(status: "Closed") }
  scope :overdue, -> {
    open.where("due_at < ?", Time.current)
  }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  before_validation :assign_reference, on: :create
  before_destroy { throw :abort }

  private

  def assign_reference
    self.finding_number ||= "VUL-#{SecureRandom.uuid.upcase}"
    self.identified_at ||= Time.current
  end
end
