class ItsmIncident < ApplicationRecord
  belongs_to :itsm_ticket

  validates :itsm_ticket_id, uniqueness: true
  validate :correct_ticket_type

  private

  def correct_ticket_type
    if itsm_ticket && itsm_ticket.ticket_type != "Incident"
      errors.add(:itsm_ticket, "must be an incident")
    end
  end
end
