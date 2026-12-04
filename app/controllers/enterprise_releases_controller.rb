class EnterpriseReleasesController < ApplicationController
  before_action :authorize_read!

  rescue_from Changes::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Changes::WorkflowConflict,
    ActiveRecord::RecordInvalid,
    ActiveRecord::RecordNotUnique do |error|
      redirect_to enterprise_releases_path,
        alert: error.message,
        status: :see_other
    end

  def index
    @counts = EnterpriseRelease.group(:status).count
    @status = params[:status].to_s
    @query = params[:q].to_s.strip.first(200)

    scope = EnterpriseRelease.includes(:owner).recent

    if EnterpriseRelease::STATUSES.include?(@status)
      scope = scope.where(status: @status)
    end

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      scope = scope.where(
        "name ILIKE :q OR release_number ILIKE :q OR version ILIKE :q",
        q: pattern
      )
    end

    @page = params[:page].to_i.clamp(1, 10000)
    @total = scope.count
    @releases = scope.offset((@page - 1) * 25).limit(25)
  end

  def new
    authorize_manage!
  end

  def create
    release = governance.register!(
      name: params[:name],
      version: params[:version],
      release_type: params[:release_type],
      description: params[:description]
    )

    redirect_to enterprise_release_path(release),
      notice: "Enterprise release registered",
      status: :see_other
  end

  def show
    @release = EnterpriseRelease.find(valid_id!(params[:id]))

    @changes = @release.change_requests.order(:id)

    @events = @release.enterprise_release_events
      .includes(:actor)
      .order(occurred_at: :desc, id: :desc)
      .limit(100)

    @candidate_changes = ChangeRequest.none

    if portal_can?(:change_manage) && @release.status == "Draft"
      @change_query = params[:change_q].to_s.strip.first(200)

      if @change_query.length >= 2
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@change_query)}%"

        @candidate_changes = ChangeRequest
          .where(status: %w[
            Draft Submitted UnderReview Authorised Scheduled
          ])
          .where.not(
            id: EnterpriseReleaseChange
              .joins(:enterprise_release)
              .where(
                enterprise_releases: {
                  status: Releases::Governance::ACTIVE_RELEASE_STATUSES
                }
              )
              .select(:change_request_id)
          )
          .where(
            "title ILIKE :q OR change_number ILIKE :q",
            q: pattern
          ).recent.limit(50)
      end
    end
  end

  def operate
    id = valid_id!(params[:id])
    reason = params[:evidence]

    case params[:operation]
    when "link_change"
      governance.link_change!(
        id: id,
        change_id: valid_id!(params[:change_id]),
        rationale: reason
      )
    when "plan"
      governance.plan!(
        id: id,
        starts_at: params[:starts_at],
        ends_at: params[:ends_at],
        deployment_plan: params[:deployment_plan],
        test_plan: params[:test_plan],
        rollback_plan: params[:rollback_plan],
        success_criteria: params[:success_criteria],
        rationale: reason
      )
    when "assess"
      governance.assess!(id: id, rationale: reason)
    when "start"
      governance.start!(id: id, evidence: reason)
    when "complete"
      governance.complete!(id: id, evidence: reason)
    when "fail"
      governance.fail!(id: id, evidence: reason)
    when "rollback"
      unless %w[true false].include?(params[:successful])
        return head :bad_request
      end

      governance.rollback!(
        id: id,
        successful: params[:successful] == "true",
        evidence: reason
      )
    when "reopen_plan"
      governance.reopen_plan!(id: id, rationale: reason)
    when "cancel"
      governance.cancel!(id: id, rationale: reason)
    else
      return head :bad_request
    end

    redirect_to enterprise_release_path(id),
      notice: "Release governance record updated",
      status: :see_other
  end

  private

  def governance
    Releases::Governance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def authorize_read!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :change_read
    )
  end

  def authorize_manage!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :change_manage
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
