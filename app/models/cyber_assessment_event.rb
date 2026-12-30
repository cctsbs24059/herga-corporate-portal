class CyberAssessmentEvent < ApplicationRecord
  belongs_to :cyber_scanner
  belongs_to :cyber_assessment_run, optional: true
  belongs_to :actor, class_name: "User"

  validates :action, :rationale, :occurred_at,
            presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
