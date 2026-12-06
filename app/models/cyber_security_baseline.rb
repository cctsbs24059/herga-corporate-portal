class CyberSecurityBaseline < ApplicationRecord
  STATUSES = %w[Draft Approved Retired].freeze

  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :cyber_compliance_rules,
    dependent: :restrict_with_exception

  has_many :cyber_compliance_runs,
    dependent: :restrict_with_exception

  has_many :cyber_compliance_events,
    dependent: :restrict_with_exception

  validates :code, presence: true,
    format: { with: /\A[A-Z0-9][A-Z0-9_-]{0,79}\z/ },
    uniqueness: { scope: :version }

  validates :name, presence: true,
    length: { maximum: 200 }

  validates :description, length: { in: 10..20_000 }

  validates :version, numericality: {
    only_integer: true, greater_than: 0
  }

  validates :status, inclusion: { in: STATUSES }

  validate :independent_approval

  scope :approved, -> { where(status: "Approved") }

  before_destroy { throw :abort }

  private

  def independent_approval
    return unless status == "Approved"

    if approved_by_id.blank? ||
       approved_by_id == registered_by_id ||
       approved_at.blank?
      errors.add(:approved_by, "requires independent approval")
    end
  end
end
