class InfrastructureTopologyRun < ApplicationRecord
  belongs_to :infrastructure_discovery_collector

  has_many :infrastructure_topology_observations,
           dependent: :restrict_with_error

  validates :execution_identifier, :source_digest,
            presence: true, uniqueness: true

  validates :status,
            inclusion: {
              in: %w[Successful Partial Failed]
            }
end
