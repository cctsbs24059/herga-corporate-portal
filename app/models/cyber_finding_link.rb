class CyberFindingLink < ApplicationRecord
  TARGET_TYPES = %w[
    ItsmTicket ChangeRequest GrcRisk
  ].freeze

  belongs_to :cyber_finding
  belongs_to :target, polymorphic: true
  belongs_to :linked_by, class_name: "User"

  validates :target_type, inclusion: { in: TARGET_TYPES }
  validates :target_id, uniqueness: {
    scope: [ :cyber_finding_id, :target_type ]
  }
  validates :rationale, presence: true,
            length: { minimum: 10, maximum: 20_000 }

  before_update { throw :abort }
  before_destroy { throw :abort }
end
