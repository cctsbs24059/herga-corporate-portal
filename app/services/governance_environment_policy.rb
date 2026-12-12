# frozen_string_literal: true

# HERGA Corporate Portal
# Stage 13 - Controlled Governance Environment Policy
#
# This policy controls environment eligibility only.
# It does not authenticate users or grant application permissions.

class GovernanceEnvironmentPolicy
  ENABLEMENT_KEY = "HERGA_PRODUCTION_GOVERNANCE_ENABLED".freeze

  def self.allowed?
    permitted?(
      environment: Rails.env.to_s,
      production_enabled: ENV[ENABLEMENT_KEY]
    )
  end

  def self.permitted?(environment:, production_enabled: nil)
    case environment.to_s
    when "development"
      true
    when "production"
      production_enabled == "true"
    else
      false
    end
  end
end
