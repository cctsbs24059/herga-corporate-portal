class ChangeImplementationRecord < ApplicationRecord
  OPERATIONS = %w[
    Scheduled Rescheduled Started Completed Failed
    RolledBack RollbackFailed Unscheduled
  ].freeze

  belongs_to :change_request
  belongs_to :actor, class_name: "User"

  validates :operation,
    inclusion: { in: OPERATIONS }

  validates :evidence, presence: true,
    length: { minimum: 10, maximum: 20000 }

  validates :occurred_at, presence: true

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Implementation records are append-only"
  end
end
