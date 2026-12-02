class InfrastructureServiceInstance < ApplicationRecord
  belongs_to :infrastructure_asset
  belongs_to :infrastructure_service_type

  belongs_to :last_discovery_run,
             class_name: "InfrastructureServiceDiscoveryRun",
             optional: true

  validates :instance_key, :name, presence: true

  validates :instance_key,
            uniqueness: {
              scope: [
                :infrastructure_asset_id,
                :infrastructure_service_type_id
              ]
            }

  validates :status,
            inclusion: {
              in: %w[Installed Running Stopped Unknown]
            }

  scope :installed, -> { where(status: "Installed") }
  scope :running, -> { where(status: "Running") }
end
