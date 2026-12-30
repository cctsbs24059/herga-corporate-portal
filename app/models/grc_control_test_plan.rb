class GrcControlTestPlan < ApplicationRecord
  FREQUENCIES = %w[
    Monthly Quarterly SemiAnnual Annually EventDriven
  ].freeze

  STATUSES = %w[Draft Approved Retired].freeze

  belongs_to :grc_control
  belongs_to :tester, class_name: "User"
  belongs_to :created_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :grc_control_tests, dependent: :restrict_with_exception

  validates :name, presence: true, length: { maximum: 200 }

  validates :objective, :procedure, :sampling_method, :success_criteria,
    presence: true, length: { minimum: 10, maximum: 20_000 }

  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :status, inclusion: { in: STATUSES }
  validates :next_test_at, presence: true

  validate :independent_approval

  scope :approved, -> { where(status: "Approved") }

  before_destroy { throw :abort }

  private

  def independent_approval
    return unless status == "Approved"

    if approved_by_id.blank? || approved_at.blank? ||
       [ tester_id, created_by_id, grc_control&.owner_id ].include?(approved_by_id)
      errors.add(:approved_by, "requires independent approval")
    end
  end
end
