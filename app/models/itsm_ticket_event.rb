class ItsmTicketEvent < ApplicationRecord
  belongs_to :itsm_ticket
  belongs_to :actor, class_name: "User"

  validates :event_type, :occurred_at, :description, presence: true

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  scope :recent, -> { order(occurred_at: :desc) }

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord, "Ticket audit history is append-only"
  end
end
