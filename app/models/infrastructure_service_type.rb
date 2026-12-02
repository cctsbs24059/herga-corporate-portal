class InfrastructureServiceType < ApplicationRecord
  has_many :infrastructure_service_instances,
           dependent: :restrict_with_error

  validates :code, :name, :category, presence: true
  validates :code, uniqueness: true
end
