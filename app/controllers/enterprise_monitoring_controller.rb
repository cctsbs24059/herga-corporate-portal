class EnterpriseMonitoringController < ApplicationController
  rescue_from EnterpriseMonitoring::Authorization::AccessDenied do
    head :forbidden
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = EnterpriseMonitoring::Reporting.new(
      actor: current_user,
      roles: current_portal_roles
    ).call

    @profiles = EnterpriseMonitoringProfile.order(:code).limit(100)

    @targets = EnterpriseMonitoringTarget.includes(
      :enterprise_monitoring_profile,
      :cmdb_configuration_item
    ).order(id: :desc).limit(100)
  end
end
