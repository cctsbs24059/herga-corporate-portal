class EnterpriseCyberPatchesController < ApplicationController
  before_action :authorize_read!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              Cybersecurity::PatchManagement::WorkflowConflict do |error|
    redirect_to enterprise_cyber_patches_path,
      alert: error.message, status: :see_other
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = Cybersecurity::PatchReporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    @patches = CyberPatch.order(released_on: :desc, id: :desc)
      .limit(100)

    @campaigns = CyberPatchCampaign.order(id: :desc).limit(100)

    scope = CyberPatchExposure.includes(
      :cyber_patch, :owner, :cmdb_configuration_item
    ).order(due_at: :asc, id: :asc)

    if CyberPatchExposure::STATUSES.include?(params[:status])
      scope = scope.where(status: params[:status])
    end

    if CyberPatch::SEVERITIES.include?(params[:priority])
      scope = scope.where(priority: params[:priority])
    end

    @exposures = scope.paginate(
      page: params[:page], per_page: 25
    )

    @users = User.order(:id)
    @can_manage = allowed?(:manage)
    @can_approve = allowed?(:approve)
  end

  def show
    response.headers["Cache-Control"] = "no-store"

    @exposure = CyberPatchExposure.find(params[:id])

    @campaigns = CyberPatchCampaign.where(
      status: "Draft", owner_id: current_user.id
    ).order(:id)

    @events = @exposure.cyber_patch_events
      .includes(:actor).order(occurred_at: :desc, id: :desc)

    @verifications = @exposure.cyber_patch_verifications
      .includes(:verified_by).order(id: :desc)

    @exceptions = @exposure.cyber_patch_exceptions.order(id: :desc)

    @can_manage = allowed?(:manage)
    @can_approve = allowed?(:approve)
  end

  def operate
    case params[:operation]
    when "register_patch"
      management.register_patch!(
        **fields(:reference, :vendor, :product, :title,
          :severity, :description, :applicability, :released_on)
      )
    when "register_exposure"
      management.register_exposure!(
        **fields(:patch_id, :configuration_item_id, :owner_id,
          :evidence, :assessed_at, :finding_id)
      )
    when "register_campaign"
      management.register_campaign!(
        **fields(:title, :description, :owner_id, :due_at)
      )
    when "assign"
      management.assign!(
        **fields(:id, :campaign_id, :rationale)
      )
    when "approve_campaign"
      management.approve_campaign!(
        **fields(:id, :rationale)
      )
    when "schedule"
      management.schedule!(
        **fields(:id, :change_request_id, :scheduled_at, :rationale)
      )
    when "deploy"
      management.deploy!(**fields(:id, :evidence))
    when "verify"
      management.verify!(**fields(:id, :result, :evidence))
    when "request_exception"
      management.request_exception!(
        **fields(:id, :rationale, :expires_at)
      )
    when "decide_exception"
      management.decide_exception!(
        **fields(:id, :decision, :rationale)
      )
    when "revoke_exception"
      management.revoke_exception!(**fields(:id, :rationale))
    when "close_campaign"
      management.close_campaign!(**fields(:id, :rationale))
    else
      return head :bad_request
    end

    redirect_to enterprise_cyber_patches_path,
      notice: "Patch governance operation completed",
      status: :see_other
  end

  private

  def fields(*names)
    params.permit(*names).to_h.symbolize_keys
  end

  def authorize_read!
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :read
    )
  end

  def allowed?(permission)
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
    true
  rescue Cybersecurity::Authorization::AccessDenied
    false
  end

  def management
    Cybersecurity::PatchManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end
end
