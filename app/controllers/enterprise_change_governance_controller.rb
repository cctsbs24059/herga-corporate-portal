class EnterpriseChangeGovernanceController < ApplicationController
  before_action :authorize_read!

  rescue_from Changes::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Changes::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do
    redirect_to enterprise_changes_path,
      alert: "Governance operation rejected.",
      status: :see_other
  end

  def index
    @memberships = ChangeCabMembership
      .includes(:user, :configured_by)
      .order(active: :desc, id: :asc)

    @users = User.order(:id)

    @pending = ChangeRequest
      .where(status: "UnderReview")
      .includes(:change_risk_assessment)
      .recent.limit(100)

    @risk_distribution = ChangeRequest.group(:risk_level).count
  end

  def assess
    change = ChangeRequest.find(valid_id!(params[:id]))

    Changes::RiskGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    ).assess!(
      id: change.id,
      likelihood: params[:likelihood],
      impact: params[:impact],
      rationale: params[:rationale],
      mitigation: params[:mitigation]
    )

    redirect_to enterprise_change_path(change),
      notice: "Risk assessment recorded",
      status: :see_other
  end

  def membership
    active = case params[:active]
    when "true" then true
    when "false" then false
    else
      return head :bad_request
    end

    Changes::CabGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    ).configure!(
      user_id: valid_id!(params[:user_id]),
      membership_role: params[:membership_role],
      active: active,
      rationale: params[:rationale]
    )

    redirect_to enterprise_change_governance_path,
      notice: "CAB membership configured",
      status: :see_other
  end

  private

  def authorize_read!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def valid_id!(value)
    text = value.to_s

    unless text.match?(/\A[1-9]\d{0,18}\z/) &&
           text.to_i <= 9_223_372_036_854_775_807
      raise ActiveRecord::RecordNotFound
    end

    text.to_i
  end
end
