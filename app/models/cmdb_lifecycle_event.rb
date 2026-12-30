class CmdbLifecycleEvent < ApplicationRecord
  EVENT_TYPES = %w[
    Registered Discovered Reconciled Updated
    Activated Deactivated Retired Restored
    OwnershipChanged CriticalityChanged
    ClassificationChanged
  ].freeze

  belongs_to :cmdb_configuration_item

  belongs_to :actor,
             class_name: "User",
             optional: true

  validates :event_type,
            inclusion: { in: EVENT_TYPES }

  validates :occurred_at, presence: true

  validates :previous_status, :new_status,
            inclusion: {
              in: CmdbConfigurationItem::STATUSES
            },
            allow_nil: true

  before_update :prevent_modification
  before_destroy :prevent_modification

  scope :recent, -> {
    order(occurred_at: :desc, id: :desc)
  }

  private

  def prevent_modification
    raise ActiveRecord::ReadOnlyRecord,
          "Historical CMDB evidence is append-only"
  end
end
