class CyberPatchEvent < ApplicationRecord
  belongs_to :cyber_patch_exposure, optional: true
  belongs_to :cyber_patch_campaign, optional: true
  belongs_to :cyber_patch, optional: true
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true
  validates :rationale, length: { in: 10..20_000 }

  validate do
    subjects = [
      cyber_patch_exposure_id,
      cyber_patch_campaign_id,
      cyber_patch_id
    ].compact

    errors.add(:base, "Exactly one audit subject required") unless
      subjects.size == 1
  end

  before_update { throw :abort }
  before_destroy { throw :abort }
end
