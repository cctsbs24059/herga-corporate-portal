class ItsmTicketRelationship < ApplicationRecord
  TYPES = %w[Related Duplicate CausedBy ParentOf].freeze

  belongs_to :source_ticket, class_name: "ItsmTicket"
  belongs_to :target_ticket, class_name: "ItsmTicket"
  belongs_to :created_by, class_name: "User"

  validates :relationship_type, inclusion: { in: TYPES }

  validates :target_ticket_id,
            uniqueness: {
              scope: %i[source_ticket_id relationship_type]
            }

  validate :different_tickets

  private

  def different_tickets
    if source_ticket && source_ticket == target_ticket
      errors.add(:target_ticket, "cannot reference itself")
    end
  end
end
