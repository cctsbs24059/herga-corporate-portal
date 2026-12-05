# frozen_string_literal: true

class GrcRiskConfigurationItem < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :cmdb_configuration_item

  validates :cmdb_configuration_item_id,
            uniqueness: { scope: :grc_risk_id }

  validates :rationale, presence: true,
            length: { maximum: 20_000 }
end
