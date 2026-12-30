# frozen_string_literal: true

class GrcRiskBusinessService < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :cmdb_business_service

  validates :cmdb_business_service_id,
            uniqueness: { scope: :grc_risk_id }

  validates :rationale, presence: true,
            length: { maximum: 20_000 }
end
