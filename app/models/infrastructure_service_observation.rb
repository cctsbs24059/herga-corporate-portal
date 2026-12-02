class InfrastructureServiceObservation < ApplicationRecord
  belongs_to :infrastructure_service_discovery_run

  belongs_to :infrastructure_asset,
             optional: true

  validates :target_hostname, :status, presence: true

  validates :status,
            inclusion: {
              in: %w[Successful Partial Failed Unmatched]
            }
end
