class ItsmSlaPolicy < ApplicationRecord
  validates :code, :name, presence: true
  validates :code, uniqueness: true

  validates :ticket_type, inclusion: { in: ItsmTicket::TYPES }
  validates :priority, inclusion: { in: ItsmTicket::PRIORITIES }

  validates :response_minutes, :resolution_minutes,
            numericality: { only_integer: true, greater_than: 0 }

  validate :valid_targets

  scope :active, -> { where(active: true) }

  private

  def valid_targets
    if response_minutes && resolution_minutes &&
       resolution_minutes < response_minutes
      errors.add(:resolution_minutes, "must not precede response target")
    end
  end
end
