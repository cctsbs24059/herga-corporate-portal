class ServiceRequestsController < ApplicationController
  PAGE_SIZE = 25

  before_action :authorize_self_service!
  before_action :authorize_read!,
    only: %i[register workspace]
  before_action :authorize_manage!,
    only: %i[operate catalogue_admin catalogue_operation]

  rescue_from Itsm::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Itsm::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              ActionController::ParameterMissing,
              ArgumentError do |error|
    Rails.logger.warn(
      "Service request operation rejected: #{error.class.name}"
    )

    redirect_to service_portal_path,
      alert: "The operation could not be completed. Check the supplied information and workflow requirements.",
      status: :see_other
  end

  def index
    @catalogue_count = manager.available_catalogue.count
    @request_count = manager.own_requests.count
    @open_count = manager.own_requests.where.not(
      status: %w[Closed Cancelled Resolved]
    ).count
  end

  def catalogue
    scope = manager.available_catalogue

    if params[:q].present?
      term = search_term
      scope = scope.where(
        "itsm_service_catalogue_items.name ILIKE ? OR itsm_service_catalogue_items.code ILIKE ?",
        term, term
      )
    end

    @items = paginate(scope)
  end

  def new_request
    @item = manager.available_catalogue.find(
      valid_id!(params[:id])
    )
  end

  def create
    values = params.require(:request).permit(
      :catalogue_item_id, :description
    )

    ticket = manager.submit!(
      catalogue_item_id: valid_id!(values[:catalogue_item_id]),
      description: values[:description]
    )

    redirect_to my_service_request_path(ticket.id),
      notice: "Service request submitted.",
      status: :see_other
  end

  def mine
    @tickets = paginate(
      filtered(manager.own_requests).recent
    )
  end

  def show
    @ticket = manager.own_requests.find(ticket_id)
    @request = @ticket.itsm_service_request
    @comments = manager.own_public_comments(ticket_id: @ticket.id)
    @management = false
  end

  def communicate
    values = params.require(:request).permit(:body)

    manager.add_comment!(
      ticket_id: ticket_id,
      body: values[:body],
      visibility: "Public",
      management: false
    )

    redirect_to my_service_request_path(ticket_id),
      notice: "Communication recorded.",
      status: :see_other
  end

  def withdraw
    values = params.require(:request).permit(:rationale)

    manager.cancel_own!(
      ticket_id: ticket_id,
      rationale: values[:rationale]
    )

    redirect_to my_service_request_path(ticket_id),
      notice: "Request withdrawn.",
      status: :see_other
  end

  def register
    @summary = Itsm::ServiceRequestSummary.call(
      actor: current_user,
      roles: current_portal_roles
    )

    scope = filtered(manager.enterprise_requests)

    if params[:approval] == "Pending"
      scope = scope.joins(:itsm_service_request)
        .where(
          itsm_service_requests: {
            approval_status: "Pending"
          },
          status: "Pending"
        )
    end

    @tickets = paginate(scope.recent)
  end

  def workspace
    @ticket = manager.enterprise_requests.find(ticket_id)
    @request = @ticket.itsm_service_request
    @comments = @ticket.itsm_ticket_comments.order(
      created_at: :desc
    )
    @management = true
    @groups = ItsmAssignmentGroup.active.order(:name)
    @events = @ticket.itsm_ticket_events.order(
      occurred_at: :desc
    )
    @links = @ticket.itsm_ticket_cis.includes(
      :cmdb_configuration_item
    )
  end

  def operate
    values = params.require(:request).permit(
      :decision, :rationale, :group_id,
      :assignee_id, :status, :fulfilment_summary,
      :body, :visibility, :ci_id
    )

    case params[:operation]
    when "approve"
      manager.decide!(
        ticket_id: ticket_id,
        decision: values[:decision],
        rationale: values[:rationale]
      )
    when "assign"
      manager.assign!(
        ticket_id: ticket_id,
        group_id: valid_id!(values[:group_id]),
        assignee_id: optional_id(values[:assignee_id]),
        rationale: values[:rationale]
      )
    when "transition"
      manager.transition!(
        ticket_id: ticket_id,
        status: values[:status],
        rationale: values[:rationale],
        fulfilment_summary: values[:fulfilment_summary]
      )
    when "comment"
      manager.add_comment!(
        ticket_id: ticket_id,
        body: values[:body],
        visibility: values[:visibility],
        management: true
      )
    when "link_ci"
      manager.link_ci!(
        ticket_id: ticket_id,
        ci_id: valid_id!(values[:ci_id]),
        rationale: values[:rationale]
      )
    else
      return head :not_found
    end

    redirect_to enterprise_service_request_path(ticket_id),
      notice: "Request operation completed.",
      status: :see_other
  end

  def catalogue_admin
    @items = paginate(
      ItsmServiceCatalogueItem.order(:name)
    )
    @groups = ItsmAssignmentGroup.active.order(:name)
    @services = CmdbBusinessService.where.not(
      status: "Retired"
    ).order(:name)
  end

  def catalogue_operation
    values = params.require(:item).permit(
      :code, :name, :description,
      :approval_required, :group_id,
      :business_service_id, :status
    )

    service = Itsm::CatalogueManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )

    ApplicationRecord.transaction do
      case params[:operation]
      when "register"
        service.register!(
          code: values[:code],
          name: values[:name],
          description: values[:description],
          approval_required: values[:approval_required],
          group_id: optional_id(values[:group_id]),
          business_service_id: optional_id(
            values[:business_service_id]
          )
        )
      when "update"
        service.update!(
          item_id: ticket_id,
          attributes: {
            name: values[:name],
            description: values[:description],
            approval_required: values[:approval_required],
            itsm_assignment_group_id: optional_id(
              values[:group_id]
            ),
            cmdb_business_service_id: optional_id(
              values[:business_service_id]
            )
          }
        )
      when "transition"
        service.transition!(
          item_id: ticket_id,
          status: values[:status]
        )
      else
        return head :not_found
      end
    end

    redirect_to service_catalogue_admin_path,
      notice: "Catalogue operation completed.",
      status: :see_other
  end

  private

  def manager
    @manager ||= Itsm::ServiceRequestManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def authorize_permission!(permission)
    Itsm::RequestAuthorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end

  def authorize_self_service!
    authorize_permission!(:self_service)
  end

  def authorize_read!
    authorize_permission!(:read)
  end

  def authorize_manage!
    authorize_permission!(:manage)
  end

  def valid_id!(value)
    text = value.to_s
    unless text.match?(/\A[1-9][0-9]{0,18}\z/)
      raise ActiveRecord::RecordNotFound
    end

    id = text.to_i
    raise ActiveRecord::RecordNotFound if id > 9_223_372_036_854_775_807
    id
  end

  def optional_id(value)
    value.blank? ? nil : valid_id!(value)
  end

  def ticket_id
    valid_id!(params[:id])
  end

  def search_term
    "%" + ActiveRecord::Base.sanitize_sql_like(
      params[:q].to_s.strip.first(200)
    ) + "%"
  end

  def filtered(scope)
    if params[:q].present?
      term = search_term
      scope = scope.where(
        "itsm_tickets.ticket_number ILIKE ? OR itsm_tickets.short_description ILIKE ?",
        term, term
      )
    end

    if ItsmTicket::STATUSES.include?(params[:status])
      scope = scope.where(status: params[:status])
    end

    scope
  end

  def paginate(scope)
    @page = params[:page].to_s.to_i.clamp(1, 10_000)
    @total = scope.count
    @pages = [ (@total.to_f / PAGE_SIZE).ceil, 1 ].max

    scope.offset(
      (@page - 1) * PAGE_SIZE
    ).limit(PAGE_SIZE)
  end
end
