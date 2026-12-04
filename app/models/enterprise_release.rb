class EnterpriseRelease < ApplicationRecord
  TYPES = %w[Major Minor Patch Emergency].freeze

  STATUSES = %w[
    Draft Planned Ready Deploying Deployed
    Failed RolledBack Cancelled
  ].freeze

  belongs_to :owner, class_name: "User"

  has_many :enterprise_release_changes,
    dependent: :restrict_with_exception

  has_many :change_requests,
    through: :enterprise_release_changes

  has_many :enterprise_release_events,
    dependent: :restrict_with_exception

  validates :release_number, presence: true, uniqueness: true
  validates :name, presence: true, length: { maximum: 200 }
  validates :version, presence: true, length: { maximum: 100 }

  validates :description, presence: true,
    length: { maximum: 20000 }

  validates :release_type, inclusion: { in: TYPES }
  validates :status, inclusion: { in: STATUSES }

  validates :deployment_plan, :test_plan,
    :rollback_plan, :success_criteria,
    presence: true,
    length: { minimum: 10, maximum: 20000 },
    unless: -> { %w[Draft Cancelled].include?(status) }

  validate :valid_period

  before_validation :assign_identity, on: :create

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  private

  def assign_identity
    self.release_number ||= "REL-#{SecureRandom.uuid.upcase}"
  end

  def valid_period
    if planned_end_at &&
       (!planned_start_at || planned_end_at <= planned_start_at)
      errors.add(:planned_end_at, "must follow the start")
    end

    unless %w[Draft Cancelled].include?(status)
      if planned_start_at.blank? || planned_end_at.blank?
        errors.add(:base, "Release schedule required")
      end
    end
  end
end
