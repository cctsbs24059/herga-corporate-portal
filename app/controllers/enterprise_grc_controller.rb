# frozen_string_literal: true

class EnterpriseGrcController < ApplicationController
  before_action :authorize_grc_read

  rescue_from Grc::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Grc::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do |error|
    redirect_to enterprise_grc_index_path,
      alert: error.is_a?(ActiveRecord::RecordNotUnique) ?
        "Duplicate record rejected" : error.message,
      status: :see_other
  end

  def index
    @report = Grc::RiskReporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    scope = GrcRisk.includes(:owner, :grc_risk_category).recent

    if params[:q].present?
      term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.first(200))}%"

      scope = scope.where(
        "title ILIKE :term OR risk_number ILIKE :term",
        term: term
      )
    end

    if GrcRisk::STATUSES.include?(params[:status])
      scope = scope.where(status: params[:status])
    end

    @page = params[:page].to_i.clamp(1, 100_000)
    @total = scope.count
    @risks = scope.offset((@page - 1) * 25).limit(25)
  end

  def show
    @risk = GrcRisk.find(params[:id])
    @assessment = @risk.latest_assessment

    @appetite = GrcRiskAppetite.find_by(
      grc_risk_category_id: @risk.grc_risk_category_id,
      status: "Approved"
    )

    @users = User.order(:id)
  end

  def new
    authorize_grc!(:grc_manage)
    @categories = GrcRiskCategory.active.order(:name)
    @users = User.order(:id)
  end

  def create
    risk = manager.register!(
      **fields(:category_id, :owner_id, :title, :description,
               :cause, :consequence)
    )

    redirect_to enterprise_grc_path(risk),
      notice: "Risk registered", status: :see_other
  end

  def operate
    id = params[:id]

    case params[:operation]
    when "assess"
      manager.assess!(
        id: id,
        **fields(:inherent_likelihood, :inherent_impact,
                 :residual_likelihood, :residual_impact,
                 :rationale, :existing_controls, :evidence)
      )
    when "treatment"
      manager.treatment!(
        id: id,
        **fields(:assigned_to_id, :strategy, :description,
                 :success_criteria, :due_at)
      )
    when "progress"
      manager.treatment_progress!(
        id: id,
        **fields(:treatment_id, :status, :rationale)
      )
    when "request_acceptance"
      manager.request_acceptance!(id: id, rationale: params[:rationale])
    when "decide"
      manager.decide!(
        id: id,
        **fields(:decision, :rationale, :expires_at)
      )
    when "close"
      manager.close!(id: id, rationale: params[:rationale])
    when "link"
      manager.link!(
        id: id,
        **fields(:kind, :target_id, :rationale)
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_grc_path(id),
      notice: "Governance operation completed", status: :see_other
  end

  def administration
    @categories = GrcRiskCategory.order(:name)
    @appetites = GrcRiskAppetite.includes(:grc_risk_category).order(id: :desc)
    @authorities = GrcRiskAuthority.includes(:user).order(id: :desc)
    @users = User.order(:id)
  end

  def configure
    service = Grc::Administration.new(
      actor: current_user, roles: current_portal_roles
    )

    case params[:operation]
    when "category"
      service.category!(**fields(:code, :name, :description))
    when "appetite"
      service.draft_appetite!(
        **fields(:category_id, :appetite_score, :tolerance_score, :rationale)
      )
    when "approve_appetite"
      service.approve_appetite!(**fields(:id, :rationale))
    when "authority"
      service.authority!(
        **fields(:user_id, :maximum_score, :valid_until, :rationale)
      )
    when "revoke_authority"
      service.revoke_authority!(**fields(:id, :rationale))
    else
      return head :bad_request
    end

    redirect_to administration_enterprise_grc_index_path,
      notice: "Governance configuration updated", status: :see_other
  end

  private

  def fields(*keys)
    keys.index_with { |key| params[key] }
  end

  def manager
    Grc::RiskManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end

  def authorize_grc_read
    authorize_grc!(:grc_read)
  end

  def authorize_grc!(permission)
    Grc::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end
end
