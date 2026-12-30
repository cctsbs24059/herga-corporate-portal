class ItsmSlaMeasurement < ApplicationRecord
  METRICS = %w[Response Resolution].freeze
  STATUSES = %w[Running Met Breached Cancelled].freeze

  belongs_to :itsm_ticket
  belongs_to :itsm_sla_policy

  validates :metric, inclusion: { in: METRICS }
  validates :status, inclusion: { in: STATUSES }
  validates :started_at, :due_at, presence: true

  validates :metric, uniqueness: {
    scope: %i[itsm_ticket_id itsm_sla_policy_id]
  }

  validate :valid_chronology

  private

  def valid_chronology
    if started_at && due_at && due_at < started_at
      errors.add(:due_at, "cannot precede start")
    end

    if started_at && completed_at && completed_at < started_at
      errors.add(:completed_at, "cannot precede start")
    end
  end
end
