class ItsmServiceRequest < ApplicationRecord
  APPROVAL_STATES = %w[
    NotRequested Pending Approved Rejected NotRequired
  ].freeze

  belongs_to :itsm_ticket
  belongs_to :itsm_service_catalogue_item, optional: true

  validates :itsm_ticket_id, uniqueness: true

  validates :approval_status,
            inclusion: { in: APPROVAL_STATES }

  validate :correct_ticket_type

  private

  def correct_ticket_type
    if itsm_ticket && itsm_ticket.ticket_type != "ServiceRequest"
      errors.add(:itsm_ticket, "must be a service request")
    end
  end
end
