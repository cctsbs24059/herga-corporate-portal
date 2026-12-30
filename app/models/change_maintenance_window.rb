class ChangeMaintenanceWindow < ApplicationRecord
  TYPES = %w[Maintenance Blackout].freeze

  belongs_to :configured_by, class_name: "User"

  has_many :change_requests,
    dependent: :restrict_with_exception

  validates :name, presence: true,
    length: { maximum: 200 }

  validates :window_type, inclusion: { in: TYPES }

  validates :starts_at, :ends_at, presence: true

  validates :rationale, presence: true,
    length: { minimum: 10, maximum: 2000 }

  validate :valid_period

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  scope :overlapping, ->(start_at, end_at) {
    where("starts_at < ? AND ends_at > ?", end_at, start_at)
  }

  private

  def valid_period
    if starts_at && ends_at && ends_at <= starts_at
      errors.add(:ends_at, "must follow the start")
    end
  end

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Maintenance window records are immutable"
  end
end
