class InfrastructureConfigurationObservation < ApplicationRecord
  STATUSES = %w[Successful Partial Failed Quarantined].freeze

  belongs_to :infrastructure_configuration_run
  belongs_to :infrastructure_asset, optional: true

  validates :target_hostname, :observed_at, presence: true

  validates :target_hostname,
            uniqueness: {
              scope: :infrastructure_configuration_run_id
            }

  validates :status, inclusion: { in: STATUSES }

  scope :quarantined, -> { where(status: "Quarantined") }
end
