# frozen_string_literal: true

class InfrastructureAvailabilityPolicyChange < ApplicationRecord
  belongs_to :infrastructure_asset
  belongs_to :user
  validates :previous_override, :new_override,
            inclusion: { in: Infrastructure::AvailabilityPolicy::OVERRIDES }
  validates :reason, presence: true, length: { maximum: 1000 }
end
