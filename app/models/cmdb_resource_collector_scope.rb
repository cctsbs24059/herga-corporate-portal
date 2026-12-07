class CmdbResourceCollectorScope < ApplicationRecord
  STATUSES = %w[Pending Active Revoked].freeze

  belongs_to :enterprise_collector_target
  belongs_to :cmdb_configuration_item
  belongs_to :cmdb_source_reference

  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :cmdb_resource_evidence_observations,
    dependent: :restrict_with_exception

  validates :status, inclusion: { in: STATUSES }
  validates :rationale, presence: true

  validates :cmdb_source_reference_id,
    uniqueness: { scope: :enterprise_collector_target_id }

  validate :consistent_source_reference
  validate :independent_approval

  scope :active, -> { where(status: "Active") }

  private

  def consistent_source_reference
    return unless cmdb_source_reference

    unless cmdb_source_reference.cmdb_configuration_item_id ==
           cmdb_configuration_item_id
      errors.add(
        :cmdb_source_reference,
        "must belong to the authorised configuration item"
      )
    end
  end

  def independent_approval
    return unless status == "Active"

    if approved_by_id.blank? ||
       approved_at.blank? ||
       approved_by_id == registered_by_id ||
       revoked_at.present?

      errors.add(:status, "requires independent approval")
    end
  end
end
