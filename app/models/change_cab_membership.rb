class ChangeCabMembership < ApplicationRecord
  belongs_to :user
  belongs_to :configured_by, class_name: "User"

  validates :user_id, uniqueness: true

  validates :membership_role,
    inclusion: { in: %w[Member Chair] }

  validates :rationale,
    presence: true,
    length: { minimum: 10, maximum: 2000 }

  scope :active, -> { where(active: true) }
end
