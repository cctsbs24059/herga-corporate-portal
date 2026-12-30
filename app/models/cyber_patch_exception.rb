class CyberPatchException < ApplicationRecord
  STATUSES = %w[
    Requested Approved Rejected Revoked
  ].freeze

  belongs_to :cyber_patch_exposure
  belongs_to :requested_by, class_name: "User"

  belongs_to :approved_by,
    class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :rationale, length: { in: 10..20_000 }
  validates :requested_at, :expires_at, presence: true

  validate :valid_duration

  scope :current, ->(now: Time.current) {
    where(status: "Approved", revoked_at: nil)
      .where("approved_at <= ? AND expires_at > ?", now, now)
  }

  before_destroy { throw :abort }

  private

  def valid_duration
    return unless requested_at && expires_at

    unless expires_at > requested_at &&
           expires_at <= requested_at + 90.days
      errors.add(:expires_at, "must be within 90 days")
    end
  end
end
