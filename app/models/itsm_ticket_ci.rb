class ItsmTicketCi < ApplicationRecord
  RELATIONSHIPS = %w[Affected Suspected Related].freeze

  belongs_to :itsm_ticket
  belongs_to :cmdb_configuration_item

  validates :cmdb_configuration_item_id,
            uniqueness: { scope: :itsm_ticket_id }

  validates :relationship_type,
            inclusion: { in: RELATIONSHIPS }
end
