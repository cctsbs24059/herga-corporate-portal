class EnterpriseOperationalIntelligenceController < ApplicationController
  rescue_from EnterpriseMonitoring::Authorization::AccessDenied do
    head :forbidden
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = EnterpriseMonitoring::OperationalIntelligence.new(
      actor: current_user,
      roles: current_portal_roles
    ).call
  end
end
