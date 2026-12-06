class EnterpriseOperationsController < ApplicationController
  rescue_from EnterpriseMonitoring::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from EnterpriseMonitoring::Management::WorkflowConflict,
              ActiveRecord::RecordInvalid do |error|
    redirect_to enterprise_operations_path,
                alert: error.message,
                status: :see_other
  end

  before_action :authorise_read

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = EnterpriseMonitoring::OperationalReporting.new(
      actor: current_user,
      roles: current_portal_roles
    ).call

    @collectors = EnterpriseMonitoringCollector.order(:code).limit(100)

    @events = EnterpriseOperationalEvent.includes(
      enterprise_monitoring_target: :cmdb_configuration_item
    ).order(occurred_at: :desc, id: :desc).limit(50)

    @alerts = EnterpriseMonitoringAlert.open.includes(
      enterprise_alert_rule: {
        enterprise_monitoring_target: :cmdb_configuration_item
      }
    ).order(first_detected_at: :desc).limit(100)

    @can_manage = begin
      authorise!(:manage)
      true
    rescue EnterpriseMonitoring::Authorization::AccessDenied
      false
    end
  end

  def operate
    authorise!(:manage)

    case params[:operation]
    when "acknowledge"
      EnterpriseMonitoring::AlertManagement.new(
        actor: current_user,
        roles: current_portal_roles
      ).acknowledge!(
        id: params[:alert_id],
        rationale: params[:rationale]
      )

    when "evaluate"
      job = EnterpriseAlertEvaluationJob.perform_later(current_user.id)

      unless job && job.successfully_enqueued?
        raise EnterpriseMonitoring::Management::WorkflowConflict,
          "Alert evaluation could not be enqueued"
      end

    else
      return head :bad_request
    end

    redirect_to enterprise_operations_path,
                notice: "Operation accepted",
                status: :see_other
  end

  private

  def authorise_read
    authorise!(:read)
  end

  def authorise!(permission)
    EnterpriseMonitoring::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end
end
