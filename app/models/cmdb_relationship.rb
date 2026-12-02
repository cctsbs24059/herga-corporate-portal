class CmdbRelationship < ApplicationRecord
  STATUSES = %w[Active Inactive Retired].freeze

  belongs_to :cmdb_relationship_type

  belongs_to :source_ci,
             class_name: "CmdbConfigurationItem"

  belongs_to :target_ci,
             class_name: "CmdbConfigurationItem"

  validates :status, inclusion: { in: STATUSES }

  validates :source_system, presence: true

  validates :target_ci_id,
            uniqueness: {
              scope: [
                :source_ci_id,
                :cmdb_relationship_type_id
              ]
            }

  validate :distinct_configuration_items

  scope :active, -> { where(status: "Active") }

  private

  def distinct_configuration_items
    if source_ci && target_ci && source_ci == target_ci
      errors.add(:target_ci, "cannot reference the source CI")
    end
  end
end
