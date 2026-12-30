class InfrastructureDiscoveryCollector < ApplicationRecord
  has_many :infrastructure_service_discovery_runs,
           dependent: :restrict_with_error

  validates :name, :collector_type, presence: true
  validates :name, uniqueness: true

  validates :status,
            inclusion: { in: %w[Active Disabled] }

  scope :active, -> { where(status: "Active") }
end
