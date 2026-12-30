class CyberComplianceResult < ApplicationRecord
  STATUSES = %w[
    Compliant NonCompliant InsufficientEvidence
    NotApplicable Error
  ].freeze

  belongs_to :cyber_compliance_run
  belongs_to :cyber_compliance_rule
  belongs_to :infrastructure_configuration_resource
  belongs_to :infrastructure_configuration_run
  belongs_to :cmdb_configuration_item, optional: true

  has_many :cyber_compliance_events,
    dependent: :restrict_with_exception

  validates :status, inclusion: { in: STATUSES }
  validates :rationale, :observed_at, presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
