class CmdbServiceDependency < ApplicationRecord
  DEPENDENCY_TYPES = %w[
    Required Optional Redundant Supporting
  ].freeze

  STATUSES = %w[Active Inactive Retired].freeze

  belongs_to :cmdb_business_service
  belongs_to :cmdb_configuration_item

  validates :dependency_type,
            inclusion: { in: DEPENDENCY_TYPES }

  validates :status,
            inclusion: { in: STATUSES }

  validates :cmdb_configuration_item_id,
            uniqueness: {
              scope: :cmdb_business_service_id
            }

  scope :active, -> { where(status: "Active") }
end
