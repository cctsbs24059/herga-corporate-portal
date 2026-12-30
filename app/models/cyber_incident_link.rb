class CyberIncidentLink < ApplicationRecord
  TARGET_TYPES = %w[
    CmdbConfigurationItem CyberFinding
    ItsmTicket ChangeRequest GrcRisk
  ].freeze

  belongs_to :cyber_incident
  belongs_to :target, polymorphic: true
  belongs_to :linked_by, class_name: "User"

  validates :target_type, inclusion: { in: TARGET_TYPES }

  validates :target_id, uniqueness: {
    scope: [ :cyber_incident_id, :target_type ]
  }

  validates :rationale, length: { in: 10..20_000 }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
