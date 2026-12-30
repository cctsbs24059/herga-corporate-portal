class InfrastructureConfigurationRun < ApplicationRecord
  STATUSES = %w[Successful Partial Failed].freeze

  belongs_to :infrastructure_discovery_collector

  has_many :infrastructure_configuration_observations,
           dependent: :restrict_with_exception

  has_many :infrastructure_configuration_resources,
           foreign_key: :last_discovery_run_id,
           dependent: :restrict_with_exception

  validates :execution_identifier, :source_digest,
            presence: true, uniqueness: true

  validates :status, inclusion: { in: STATUSES }

  validates :targets_total,
            :targets_successful,
            :targets_partial,
            :targets_failed,
            :targets_quarantined,
            :resources_observed,
            :resources_reconciled,
            :resources_quarantined,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            }

  scope :recent, -> { order(created_at: :desc) }
end
