class ItsmGroupMembership < ApplicationRecord
  ROLES = %w[Member Lead].freeze

  belongs_to :itsm_assignment_group
  belongs_to :user

  validates :user_id,
            uniqueness: { scope: :itsm_assignment_group_id }

  validates :membership_role, inclusion: { in: ROLES }

  scope :active, -> { where(active: true) }
end
