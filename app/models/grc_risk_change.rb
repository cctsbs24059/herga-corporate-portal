# frozen_string_literal: true

class GrcRiskChange < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :change_request

  validates :change_request_id,
            uniqueness: { scope: :grc_risk_id }

  validates :rationale, presence: true,
            length: { maximum: 20_000 }
end
