class CyberPatchExposure < ApplicationRecord
  STATUSES = %w[
    Missing Planned Scheduled Deployed Verified
  ].freeze

  belongs_to :cyber_patch
  belongs_to :cmdb_configuration_item

  belongs_to :cyber_patch_campaign, optional: true
  belongs_to :cyber_finding, optional: true
  belongs_to :change_request, optional: true

  belongs_to :owner, class_name: "User"
  belongs_to :registered_by, class_name: "User"

  belongs_to :deployed_by,
    class_name: "User", optional: true

  belongs_to :verified_by,
    class_name: "User", optional: true

  has_many :cyber_patch_verifications,
    dependent: :restrict_with_exception

  has_many :cyber_patch_exceptions,
    dependent: :restrict_with_exception

  has_many :cyber_patch_events,
    dependent: :restrict_with_exception

  validates :cmdb_configuration_item_id,
    uniqueness: { scope: :cyber_patch_id }

  validates :status, inclusion: { in: STATUSES }

  validates :priority,
    inclusion: { in: CyberPatch::SEVERITIES }

  validates :evidence, length: { in: 10..20_000 }
  validates :assessed_at, :due_at, presence: true

  scope :open, -> { where.not(status: "Verified") }

  scope :overdue, -> {
    open.where("due_at < ?", Time.current)
  }

  def current_exception?(now: Time.current)
    status != "Verified" &&
      cyber_patch_exceptions.current(now: now).exists?
  end

  before_destroy { throw :abort }
end
