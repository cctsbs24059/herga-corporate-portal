class EnterpriseChangeSchedulingController < ApplicationController
  before_action :authorize_read!

  rescue_from Changes::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Changes::WorkflowConflict,
    ActiveRecord::RecordInvalid do |error|
      redirect_to enterprise_change_scheduling_path,
        alert: error.message,
        status: :see_other
    end

  def index
    @windows = ChangeMaintenanceWindow
      .includes(:configured_by)
      .order(starts_at: :desc)
      .limit(200)

    @scheduled_changes = ChangeRequest
      .where(status: %w[
        Scheduled Implementing Implemented Failed RolledBack
      ])
      .includes(:change_maintenance_window)
      .order(planned_start_at: :desc)
      .limit(200)

    @authorised_changes = ChangeRequest
      .where(status: "Authorised")
      .recent.limit(100)
  end

  def window
    service.configure_window!(
      name: params[:name],
      window_type: params[:window_type],
      starts_at: params[:starts_at],
      ends_at: params[:ends_at],
      rationale: params[:rationale]
    )

    redirect_to enterprise_change_scheduling_path,
      notice: "Change window registered",
      status: :see_other
  end

  def operate
    id = valid_id!(params[:id])

    case params[:operation]
    when "schedule"
      service.schedule!(
        id: id,
        window_id: valid_id!(params[:window_id]),
        starts_at: params[:starts_at],
        ends_at: params[:ends_at],
        rationale: params[:evidence]
      )
    when "unschedule"
      service.unschedule!(
        id: id,
        rationale: params[:evidence]
      )
    when "start"
      service.start!(id: id, evidence: params[:evidence])
    when "complete"
      service.complete!(id: id, evidence: params[:evidence])
    when "fail"
      service.fail!(id: id, evidence: params[:evidence])
    when "rollback"
      unless %w[true false].include?(params[:successful])
        return head :bad_request
      end

      service.rollback!(
        id: id,
        successful: params[:successful] == "true",
        evidence: params[:evidence]
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_change_path(id),
      notice: "Change implementation record updated",
      status: :see_other
  end

  private

  def authorize_read!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :change_read
    )
  end

  def service
    Changes::Scheduling.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def valid_id!(value)
    text = value.to_s

    unless text.match?(/\A[1-9]\d{0,18}\z/) &&
           text.to_i <= 9223372036854775807
      raise ActiveRecord::RecordNotFound
    end

    text.to_i
  end
end
