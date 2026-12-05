class EnterpriseGrcReportingController < ApplicationController
  rescue_from Grc::AccessDenied do
    head :forbidden
  end
  def index
    response.headers["Cache-Control"] = "no-store"
    @report = reporting.call
  end
  def export
    response.headers["Cache-Control"] = "no-store"
    send_data reporting.csv, filename: "HERGA_GRC_#{Time.current.strftime('%Y%m%d_%H%M%S')}.csv", type: "text/csv; charset=utf-8", disposition: "attachment"
  end
  private
  def reporting
    Grc::ExecutiveReporting.new(actor: current_user, roles: current_portal_roles)
  end
end
