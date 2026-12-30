class ItsmAssignmentGroup < ApplicationRecord
  belongs_to :manager, class_name: "User", optional: true

  has_many :itsm_group_memberships,
           dependent: :restrict_with_exception

  has_many :members,
           through: :itsm_group_memberships,
           source: :user

  validates :code, :name, presence: true
  validates :code, uniqueness: true

  scope :active, -> { where(active: true) }
end
