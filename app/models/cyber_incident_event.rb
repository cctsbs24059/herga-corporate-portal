class CyberIncidentEvent < ApplicationRecord
  belongs_to :cyber_incident
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true
  validates :rationale, length: { in: 10..20_000 }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
