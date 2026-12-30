class ChangeTicketLink < ApplicationRecord
  belongs_to :change_request
  belongs_to :itsm_ticket

  validates :itsm_ticket_id,
    uniqueness: { scope: :change_request_id }

  validates :description,
    presence: true,
    length: { minimum: 10, maximum: 2000 }
end
