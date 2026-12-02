class CmdbCiType < ApplicationRecord
  has_many :cmdb_configuration_items,
           dependent: :restrict_with_exception

  validates :code, :name, :category, presence: true

  validates :code,
            uniqueness: true,
            format: { with: /\A[a-z][a-z0-9_]*\z/ }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:category, :name) }
end
