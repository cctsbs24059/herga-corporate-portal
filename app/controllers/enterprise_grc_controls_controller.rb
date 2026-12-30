# frozen_string_literal: true

class EnterpriseGrcControlsController < ApplicationController
  before_action :authorize_read

  rescue_from Grc::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Grc::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do |error|
    redirect_to enterprise_grc_controls_path,
      alert: error.is_a?(ActiveRecord::RecordNotUnique) ?
        "Duplicate record rejected" : error.message,
      status: :see_other
  end

  def index
    @report = Grc::ControlReporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    scope = GrcControl.includes(:owner).recent

    if params[:q].present?
      term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.first(200))}%"

      scope = scope.where(
        "name ILIKE :term OR control_number ILIKE :term",
        term: term
      )
    end

    if GrcControl::STATUSES.include?(params[:status])
      scope = scope.where(status: params[:status])
    end

    @page = params[:page].to_i.clamp(1, 100_000)
    @total = scope.count
    @controls = scope.offset((@page - 1) * 25).limit(25)
  end

  def new
    authorize!(:grc_manage)
    @users = User.order(:id)
  end

  def create
    control = manager.register!(
      **fields(
        :owner_id, :name, :description, :objective,
        :control_nature, :execution_method, :frequency,
        :key_control, :execution_procedure,
        :evidence_requirements
      )
    )

    redirect_to enterprise_grc_control_path(control),
      notice: "Control registered", status: :see_other
  end

  def show
    @control = GrcControl.find(params[:id])
    @assessment = @control.latest_assessment

    @mappings = @control.grc_risk_controls.includes(
      :grc_risk, :mapped_by, :approved_by
    ).order(:id)

    @risks = GrcRisk.open.recent.limit(100)
  end

  def operate
    id = params[:id]

    case params[:operation]
    when "assess"
      manager.assess!(
        id: id,
        **fields(:design_adequacy, :implementation_status,
                 :rationale, :evidence, :limitations)
      )
    when "transition"
      manager.transition!(
        id: id, **fields(:status, :rationale)
      )
    when "map"
      manager.map!(
        id: id, **fields(:risk_id, :coverage, :rationale)
      )
    when "approve_mapping"
      manager.approve_mapping!(
        id: id, **fields(:mapping_id, :rationale)
      )
    when "withdraw_mapping"
      manager.withdraw_mapping!(
        id: id, **fields(:mapping_id, :rationale)
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_grc_control_path(id),
      notice: "Control governance operation completed",
      status: :see_other
  end

  private

  def fields(*keys)
    keys.index_with { |key| params[key] }
  end

  def manager
    Grc::ControlManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def authorize_read
    authorize!(:grc_read)
  end

  def authorize!(permission)
    Grc::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end
end
