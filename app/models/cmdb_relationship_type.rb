class CmdbRelationshipType < ApplicationRecord
  has_many :cmdb_relationships,
           dependent: :restrict_with_exception

  validates :code, :name, :inverse_name,
            presence: true

  validates :code,
            uniqueness: true,
            format: { with: /\A[a-z][a-z0-9_]*\z/ }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:name) }
end
