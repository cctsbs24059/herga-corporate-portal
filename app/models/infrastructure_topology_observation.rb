class InfrastructureTopologyObservation < ApplicationRecord
  belongs_to :infrastructure_topology_run

  belongs_to :infrastructure_asset,
             optional: true

  validates :target_hostname, presence: true

  validates :status,
            inclusion: {
              in: %w[Successful Partial Failed Unmatched]
            }
end
