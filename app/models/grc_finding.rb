class GrcFinding < ApplicationRecord
  SEVERITIES = %w[Low Medium High Critical].freeze
  STATUSES = %w[Open Remediation PendingRetest Closed].freeze

  belongs_to :grc_control
  belongs_to :grc_control_test
  belongs_to :owner, class_name: "User"
  belongs_to :raised_by, class_name: "User"
  belongs_to :closed_by, class_name: "User", optional: true
  belongs_to :retest, class_name: "GrcControlTest", optional: true

  has_many :grc_remediation_actions,
    dependent: :restrict_with_exception

  before_validation on: :create do
    self.finding_number ||= "FND-#{SecureRandom.uuid.upcase}"
  end

  validates :finding_number, presence: true, uniqueness: true
  validates :grc_control_test_id, uniqueness: true
  validates :title, presence: true, length: { maximum: 200 }
  validates :description, presence: true,
    length: { minimum: 10, maximum: 20_000 }

  validates :severity, inclusion: { in: SEVERITIES }
  validates :status, inclusion: { in: STATUSES }
  validates :due_at, presence: true

  validate :valid_source
  validate :closure_evidence
  validate :closed_immutable, on: :update

  scope :open, -> { where.not(status: "Closed") }
  scope :overdue, -> { open.where("due_at < ?", Time.current) }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  before_destroy { throw :abort }

  private

  def valid_source
    return unless grc_control_test

    unless grc_control_test.grc_control.id == grc_control_id &&
           grc_control_test.adverse? &&
           grc_control_test.grc_assurance_review&.decision == "Approved"
      errors.add(:grc_control_test, "requires approved adverse assurance")
    end
  end

  def closure_evidence
    return unless status == "Closed"

    if closed_by_id.blank? || closed_at.blank? ||
       closure_rationale.to_s.length < 10 ||
       closed_by_id == owner_id ||
       retest.blank?
      errors.add(:status, "requires independent closure evidence")
    end
  end

  def closed_immutable
    if status_in_database == "Closed" && changed?
      errors.add(:base, "Closed findings are immutable")
    end
  end
end
