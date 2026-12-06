class EnterpriseCyberIncidentsController < ApplicationController
  before_action :authorize_read!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              Cybersecurity::IncidentManagement::WorkflowConflict do |error|
    redirect_to enterprise_cyber_incidents_path,
      alert: error.message, status: :see_other
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = Cybersecurity::IncidentReporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    scope = CyberIncident.recent.includes(:owner)

    if CyberIncident::STATUSES.include?(params[:status])
      scope = scope.where(status: params[:status])
    end

    if CyberIncident::SEVERITIES.include?(params[:severity])
      scope = scope.where(severity: params[:severity])
    end

    if params[:q].present?
      term = "%#{ActiveRecord::Base.sanitize_sql_like(
        params[:q].to_s.first(200)
      )}%"

      scope = scope.where(
        "title ILIKE :q OR incident_number ILIKE :q", q: term
      )
    end

    @incidents = scope.paginate(
      page: params[:page], per_page: 25
    )

    @can_manage = allowed?(:manage)
  end

  def new
    authorize!(:manage)
    @users = User.order(:id)
  end

  def create
    incident = management.register!(
      title: params[:title],
      description: params[:description],
      category: params[:category],
      severity: params[:severity],
      business_impact: params[:business_impact],
      owner_id: params[:owner_id],
      detected_at: params[:detected_at]
    )

    redirect_to enterprise_cyber_incident_path(incident),
      notice: "Security incident registered",
      status: :see_other
  end

  def show
    response.headers["Cache-Control"] = "no-store"

    @incident = CyberIncident.find(params[:id])

    @events = @incident.cyber_incident_events
      .includes(:actor).order(occurred_at: :desc, id: :desc)

    @evidence = @incident.cyber_incident_evidences
      .includes(:recorded_by).order(recorded_at: :desc, id: :desc)

    @links = @incident.cyber_incident_links.order(:id)

    @can_manage = allowed?(:manage)
    @can_approve = allowed?(:approve)
  end

  def operate
    case params[:operation]
    when "classify"
      management.classify!(
        id: params[:id],
        category: params[:category],
        severity: params[:severity],
        business_impact: params[:business_impact],
        rationale: params[:rationale]
      )
    when "evidence"
      management.evidence!(
        id: params[:id],
        category: params[:category],
        title: params[:title],
        content: params[:content]
      )
    when "advance"
      management.advance!(
        id: params[:id],
        status: params[:status],
        rationale: params[:rationale]
      )
    when "close"
      management.close!(
        id: params[:id],
        rationale: params[:rationale],
        verification: params[:verification]
      )
    when "link"
      management.link!(
        id: params[:id],
        kind: params[:kind],
        target_id: params[:target_id],
        rationale: params[:rationale]
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_cyber_incident_path(params[:id]),
      notice: "Incident operation completed",
      status: :see_other
  end

  private

  def authorize_read!
    authorize!(:read)
  end

  def authorize!(permission)
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end

  def allowed?(permission)
    authorize!(permission)
    true
  rescue Cybersecurity::Authorization::AccessDenied
    false
  end

  def management
    Cybersecurity::IncidentManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end
end
