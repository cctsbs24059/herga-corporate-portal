class ItsmAdministrationEvent < ApplicationRecord
  SUBJECT_TYPES = %w[
    ItsmAssignmentGroup
    ItsmGroupMembership
    ItsmSlaPolicy
  ].freeze

  belongs_to :actor, class_name: "User"

  validates :subject_type, inclusion: { in: SUBJECT_TYPES }
  validates :subject_id,
            numericality: { only_integer: true, greater_than: 0 }

  validates :action, :occurred_at, presence: true
  validates :rationale, length: { in: 10..2000 }

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  scope :recent, -> { order(occurred_at: :desc, id: :desc) }

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
          "Administrative audit history is append-only"
  end
end
