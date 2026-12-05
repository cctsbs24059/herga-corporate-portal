# frozen_string_literal: true

class GrcRiskTicket < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :itsm_ticket

  validates :itsm_ticket_id,
            uniqueness: { scope: :grc_risk_id }

  validates :rationale, presence: true,
            length: { maximum: 20_000 }
end
