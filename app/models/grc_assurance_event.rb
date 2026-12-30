class GrcAssuranceEvent < ApplicationRecord
  belongs_to :grc_control
  belongs_to :grc_finding, optional: true
  belongs_to :actor, class_name: "User"

  validates :action, :rationale, :occurred_at, presence: true

  scope :recent, -> { order(occurred_at: :desc, id: :desc) }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
