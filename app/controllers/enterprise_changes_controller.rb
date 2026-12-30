class EnterpriseChangesController < ApplicationController
  before_action :authorize_read!

  rescue_from Changes::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from ArgumentError do
    head :bad_request
  end

  rescue_from Changes::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do
    redirect_to enterprise_changes_path,
      alert: "Change operation rejected. Review the workflow requirements.",
      status: :see_other
  end

  def index
    scope = ChangeRequest.all

    @summary = scope.group(:status).count
    @status = params[:status].to_s
    @query = params[:q].to_s.strip.first(200)

    if ChangeRequest::STATUSES.include?(@status)
      scope = scope.where(status: @status)
    end

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      scope = scope.where(
        "title ILIKE :q OR change_number ILIKE :q",
        q: pattern
      )
    end

    @total = scope.count
    @pages = [ (@total.to_f / 25).ceil, 1 ].max
    @page = params[:page].to_s.to_i.clamp(1, [ @pages, 10_000 ].min)

    @changes = scope.includes(:requested_by)
      .recent.offset((@page - 1) * 25).limit(25)
  end

  def new
    authorize_manage!
    @services = CmdbBusinessService.where.not(status: "Retired").order(:name)
  end

  def create
    change = manager.register!(
      title: params[:title],
      description: params[:description],
      change_type: params[:change_type],
      business_service_id: params[:business_service_id].presence
    )

    redirect_to enterprise_change_path(change),
      notice: "Change request registered",
      status: :see_other
  end

  def show
    @change = ChangeRequest.find(valid_id!(params[:id]))
    @plan = @change.change_plan

    @events = @change.change_events.includes(:actor)
      .order(occurred_at: :desc, id: :desc).limit(100)

    @ci_links = @change.change_configuration_items
      .includes(:cmdb_configuration_item).order(:id)

    @ticket_links = @change.change_ticket_links
      .includes(:itsm_ticket).order(:id)

    @transitions = Changes::Management::TRANSITIONS.fetch(@change.status)

    @ci_candidates = CmdbConfigurationItem.none
    @ci_query = params[:ci_q].to_s.strip.first(200)

    if @ci_query.length >= 2 && portal_can?(:change_manage)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@ci_query)}%"

      @ci_candidates = CmdbConfigurationItem
        .where.not(status: "Retired")
        .where.not(id: @change.change_configuration_items.select(
          :cmdb_configuration_item_id
        ))
        .where(
          "name ILIKE :q OR ci_identifier ILIKE :q OR fqdn ILIKE :q",
          q: pattern
        )
        .order(:name).limit(50)
    end

    @ticket_candidates = ItsmTicket.none
    @ticket_query = params[:ticket_q].to_s.strip.first(200)

    if @ticket_query.length >= 2 && portal_can?(:change_manage)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@ticket_query)}%"

      @ticket_candidates = ItsmTicket
        .where.not(id: @change.change_ticket_links.select(:itsm_ticket_id))
        .where(
          "ticket_number ILIKE :q OR short_description ILIKE :q",
          q: pattern
        ).recent.limit(50)
    end
  end

  def operate
    id = valid_id!(params[:id])
    reason = params[:rationale]

    case params[:operation]
    when "plan"
      manager.plan!(
        id: id,
        implementation_plan: params[:implementation_plan],
        test_plan: params[:test_plan],
        rollback_plan: params[:rollback_plan],
        success_criteria: params[:success_criteria],
        rationale: reason
      )
    when "link_ci"
      manager.link_ci!(
        id: id,
        ci_id: valid_id!(params[:ci_id]),
        rationale: reason
      )
    when "link_ticket"
      manager.link_ticket!(
        id: id,
        ticket_id: valid_id!(params[:ticket_id]),
        rationale: reason
      )
    when "transition"
      manager.transition!(
        id: id,
        status: params[:status],
        rationale: reason
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_change_path(id),
      notice: "Change request updated",
      status: :see_other
  end

  private

  def manager
    Changes::Management.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def authorize_read!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles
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
           text.to_i <= 9_223_372_036_854_775_807
      raise ActiveRecord::RecordNotFound
    end

    text.to_i
  end
end
