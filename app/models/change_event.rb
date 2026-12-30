class ChangeEvent < ApplicationRecord
  belongs_to :change_request
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true

  validates :rationale,
    presence: true,
    length: { minimum: 10, maximum: 2000 }

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Change governance events are append-only"
  end
end
