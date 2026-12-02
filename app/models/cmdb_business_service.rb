class CmdbBusinessService < ApplicationRecord
  STATUSES = %w[Planned Active Inactive Retired].freeze

  CRITICALITIES = %w[
    Critical High Medium Low Unknown
  ].freeze

  has_many :cmdb_service_dependencies,
           dependent: :restrict_with_exception

  has_many :cmdb_configuration_items,
           through: :cmdb_service_dependencies

  validates :service_identifier, :name,
            presence: true

  validates :service_identifier,
            uniqueness: true

  validates :status,
            inclusion: { in: STATUSES }

  validates :criticality,
            inclusion: { in: CRITICALITIES }

  validates :recovery_time_minutes,
            :recovery_point_minutes,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            },
            allow_nil: true

  scope :active, -> { where(status: "Active") }
  scope :ordered, -> { order(:name, :id) }
end
