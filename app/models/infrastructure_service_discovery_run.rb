class InfrastructureServiceDiscoveryRun < ApplicationRecord
  belongs_to :infrastructure_discovery_collector

  has_many :infrastructure_service_observations,
           dependent: :restrict_with_error

  STATUSES = %w[Pending Running Successful Partial Failed].freeze

  validates :status, inclusion: { in: STATUSES }
  validates :execution_identifier, presence: true, uniqueness: true
  validates :source_digest, presence: true, uniqueness: true

  scope :recent, -> { order(created_at: :desc) }
end
