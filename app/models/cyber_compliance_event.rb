class CyberComplianceEvent < ApplicationRecord
  belongs_to :cyber_security_baseline
  belongs_to :cyber_compliance_result, optional: true
  belongs_to :cyber_finding, optional: true
  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true
  validates :rationale, length: { in: 10..20_000 }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
