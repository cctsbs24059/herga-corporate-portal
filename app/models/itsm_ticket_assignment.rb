class ItsmTicketAssignment < ApplicationRecord
  belongs_to :itsm_ticket
  belongs_to :itsm_assignment_group
  belongs_to :assigned_to, class_name: "User", optional: true
  belongs_to :assigned_by, class_name: "User"

  validates :assigned_at, :reason, presence: true

  validate :valid_period

  private

  def valid_period
    if ended_at && assigned_at && ended_at < assigned_at
      errors.add(:ended_at, "cannot precede assignment")
    end
  end
end
