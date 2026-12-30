class EnterpriseItsmController < ApplicationController
  before_action -> { require_portal_permission(:itsm_read) }

  before_action -> {
    require_portal_permission(:itsm_manage)
  }, only: [ :new_incident ]

  rescue_from Itsm::AccessDenied do
    head :forbidden
  end

  PAGE_SIZE = 25

  def index
    authorize_read!

    @summary = Itsm::IncidentSummary.call(
      actor: current_user,
      roles: current_portal_roles
    )

    @active_groups = ItsmAssignmentGroup.active.count
    @draft_catalogue = ItsmServiceCatalogueItem.where(
      status: "Draft"
    ).count

    @recent_incidents = incident_scope.recent.limit(10)
  end

  def incidents
    authorize_read!

    @query = params[:q].to_s.strip.first(200)
    @status = params[:status].to_s
    @priority = params[:priority].to_s

    scope = incident_scope.includes(
      :itsm_assignment_group,
      :itsm_category,
      :itsm_incident
    )

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      scope = scope.where(
        "ticket_number ILIKE :q OR short_description ILIKE :q",
        q: pattern
      )
    end

    if ItsmTicket::STATUSES.include?(@status)
      scope = scope.where(status: @status)
    end

    if ItsmTicket::PRIORITIES.include?(@priority)
      scope = scope.where(priority: @priority)
    end

    @total = scope.count
    @pages = [ (@total.to_f / PAGE_SIZE).ceil, 1 ].max
    @page = params[:page].to_s.to_i.clamp(1, [ @pages, 10000 ].min)

    @incidents = scope.order(opened_at: :desc, id: :desc)
                      .offset((@page - 1) * PAGE_SIZE)
                      .limit(PAGE_SIZE)
  end

  def new_incident
    authorize_read!

    @categories = ItsmCategory.active.where(
      ticket_type: "Incident"
    ).order(:name)

    @business_services = CmdbBusinessService.where.not(
      status: "Retired"
    ).order(:name)

    @requesters = User.order(:username)
  end

  def incident
    authorize_read!

    @ticket = incident_scope.find(valid_id!(params[:id]))
    @incident = @ticket.itsm_incident

    raise ActiveRecord::RecordNotFound unless @incident

    @transitions = Itsm::LifecyclePolicy.available(@ticket.status)
    @mutable = !Itsm::LifecyclePolicy.terminal?(@ticket.status)

    @groups = ItsmAssignmentGroup.active.order(:name)

    @memberships = ItsmGroupMembership.active
      .joins(:itsm_assignment_group)
      .where(itsm_assignment_groups: { active: true })
      .includes(:user, :itsm_assignment_group)

    @comments = @ticket.itsm_ticket_comments
      .includes(:author).order(created_at: :desc, id: :desc).limit(100)

    @events = @ticket.itsm_ticket_events
      .includes(:actor).order(occurred_at: :desc, id: :desc).limit(100)

    @assignments = @ticket.itsm_ticket_assignments
      .includes(:itsm_assignment_group, :assigned_to, :assigned_by)
      .order(assigned_at: :desc).limit(100)

    @ci_links = @ticket.itsm_ticket_cis
      .includes(:cmdb_configuration_item).order(:id)

    @ci_query = params[:ci_q].to_s.strip.first(200)
    @ci_candidates = CmdbConfigurationItem.none

    if @ci_query.length >= 2 && portal_can?(:itsm_manage)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@ci_query)}%"

      @ci_candidates = CmdbConfigurationItem
        .where.not(status: "Retired")
        .where.not(id: @ticket.itsm_ticket_cis.select(
          :cmdb_configuration_item_id
        ))
        .where(
          "name ILIKE :q OR ci_identifier ILIKE :q OR fqdn ILIKE :q",
          q: pattern
        )
        .order(:name).limit(50)
    end
  end

  private

  def authorize_read!
    Itsm::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def incident_scope
    ItsmTicket.where(ticket_type: "Incident")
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
