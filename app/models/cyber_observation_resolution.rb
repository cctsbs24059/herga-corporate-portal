class CyberObservationResolution < ApplicationRecord
  STATUSES = %w[
    Matched Unmatched Ambiguous OutOfScope
    Registered Existing Recurrence
  ].freeze

  belongs_to :cyber_security_observation
  belongs_to :cmdb_configuration_item, optional: true
  belongs_to :cyber_finding, optional: true
  belongs_to :resolved_by, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :rationale, :resolved_at, presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
