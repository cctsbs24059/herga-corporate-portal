class CyberPatchCampaign < ApplicationRecord
  STATUSES = %w[Draft Approved Closed].freeze

  belongs_to :owner, class_name: "User"
  belongs_to :registered_by, class_name: "User"

  belongs_to :approved_by,
    class_name: "User", optional: true

  belongs_to :closed_by,
    class_name: "User", optional: true

  has_many :cyber_patch_exposures,
    dependent: :restrict_with_exception

  has_many :cyber_patch_events,
    dependent: :restrict_with_exception

  validates :campaign_number,
    presence: true, uniqueness: true

  validates :title, presence: true,
    length: { maximum: 250 }

  validates :description, length: { in: 10..20_000 }
  validates :status, inclusion: { in: STATUSES }
  validates :due_at, presence: true

  before_validation on: :create do
    self.campaign_number ||= "PAT-#{SecureRandom.uuid.upcase}"
  end

  before_destroy { throw :abort }
end
