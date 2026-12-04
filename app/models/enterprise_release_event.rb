class EnterpriseReleaseEvent < ApplicationRecord
  belongs_to :enterprise_release
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true

  validates :evidence, presence: true,
    length: { minimum: 10, maximum: 20000 }

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Release governance events are append-only"
  end
end
