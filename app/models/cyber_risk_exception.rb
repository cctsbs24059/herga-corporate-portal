class CyberRiskException < ApplicationRecord
  belongs_to :cyber_finding
  belongs_to :requested_by, class_name: "User"
  belongs_to :approved_by, class_name: "User"

  validates :rationale, presence: true,
            length: { minimum: 10, maximum: 20_000 }
  validates :approved_at, :expires_at, presence: true

  validate :independent_approval
  validate :valid_expiry

  scope :current, -> {
    where(revoked_at: nil)
      .where("expires_at > ?", Time.current)
  }

  before_destroy { throw :abort }

  private

  def independent_approval
    if requested_by_id == approved_by_id
      errors.add(:approved_by, "must be independent")
    end
  end

  def valid_expiry
    return unless approved_at && expires_at

    unless expires_at > approved_at &&
           expires_at <= approved_at + 90.days
      errors.add(:expires_at, "must be within 90 days")
    end
  end
end
