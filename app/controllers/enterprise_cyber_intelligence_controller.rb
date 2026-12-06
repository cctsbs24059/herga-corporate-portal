class EnterpriseCyberIntelligenceController < ApplicationController
  before_action :authorise_reporting!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = reporting.call
  end

  def export
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"

    send_data(
      reporting.csv,
      filename: "HERGA_Security_Posture_#{Date.current}.csv",
      type: "text/csv; charset=utf-8",
      disposition: "attachment"
    )
  end

  private

  def reporting
    Cybersecurity::ExecutiveReporting.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def authorise_reporting!
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :read
    )
  end
end
