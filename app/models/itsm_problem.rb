class ItsmProblem < ApplicationRecord
  belongs_to :itsm_ticket

  has_many :itsm_known_errors,
           dependent: :restrict_with_exception

  validates :itsm_ticket_id, uniqueness: true
  validate :correct_ticket_type

  private

  def correct_ticket_type
    if itsm_ticket && itsm_ticket.ticket_type != "Problem"
      errors.add(:itsm_ticket, "must be a problem")
    end
  end
end
