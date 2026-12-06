class CyberFindingEvent < ApplicationRecord
  belongs_to :cyber_finding
  belongs_to :actor, class_name: "User"

  validates :action, :rationale, :occurred_at, presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
