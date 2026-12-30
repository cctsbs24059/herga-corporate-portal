class EnterpriseProblemsController < ApplicationController
  before_action :require_problem_read
  before_action :require_problem_manage,
                only: %i[new create operate known_error_operation]

  rescue_from Itsm::AccessDenied, with: :access_denied
  rescue_from ActiveRecord::RecordNotFound, with: :not_found

  rescue_from Itsm::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              ActionController::ParameterMissing,
              ArgumentError,
              with: :operation_rejected

  def index
    @summary = Itsm::ProblemSummary.call(
      actor: current_user, roles: current_portal_roles
    )

    @query = params[:q].to_s.strip.first(200)
    @status = params[:status].to_s

    scope = ItsmTicket.where(ticket_type: "Problem")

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

    @page = page_number
    @total = scope.count

    @tickets = scope.includes(:itsm_assignment_group)
                    .order(opened_at: :desc, id: :desc)
                    .offset((@page - 1) * 25)
                    .limit(25)
  end

  def new
    @categories = ItsmCategory.active.where(ticket_type: "Problem").order(:name)
    @services = CmdbBusinessService.where.not(status: "Retired").order(:name)
    @incident_id = params[:incident_id].presence
  end

  def create
    values = params.require(:problem).permit(
      :short_description, :description, :impact, :urgency,
      :category_id, :business_service_id, :incident_id
    ).to_h.symbolize_keys

    ticket = manager.register!(**values)

    redirect_to enterprise_problem_path(ticket),
                notice: "Problem registered.",
                status: :see_other
  end

  def show
    @ticket = ItsmTicket.where(ticket_type: "Problem").find(params[:id])
    @problem = @ticket.itsm_problem

    raise ActiveRecord::RecordNotFound unless @problem

    @relationships = ItsmTicketRelationship.where(
      target_ticket_id: @ticket.id,
      relationship_type: "Related",
      source_ticket_id: ItsmTicket.where(
        ticket_type: "Incident"
      ).select(:id)
    ).includes(:source_ticket)

    @known_errors = @problem.itsm_known_errors

    unless portal_can?(:itsm_manage)
      @known_errors = @known_errors.where(status: "Published")
    end

    @known_errors = @known_errors.order(created_at: :desc)
    @groups = ItsmAssignmentGroup.active.order(:name)
    @events = @ticket.itsm_ticket_events.order(occurred_at: :desc).limit(100)
    @comments = @ticket.itsm_ticket_comments.order(created_at: :desc).limit(100)
    @assignments = @ticket.itsm_ticket_assignments.order(assigned_at: :desc).limit(100)
    @cis = @ticket.itsm_ticket_cis.includes(:cmdb_configuration_item)
  end

  def known_errors
    @query = params[:q].to_s.strip.first(200)

    scope = ItsmKnownError.all

    unless portal_can?(:itsm_manage)
      scope = scope.where(status: "Published")
    end

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      scope = scope.where(
        "title ILIKE :q OR description ILIKE :q OR workaround ILIKE :q",
        q: pattern
      )
    end

    @page = page_number
    @total = scope.count

    @known_errors = scope.includes(itsm_problem: :itsm_ticket)
                         .order(created_at: :desc, id: :desc)
                         .offset((@page - 1) * 25)
                         .limit(25)
  end

  def recurring
    @candidates = Itsm::RecurringIncidentCandidates.call(
      actor: current_user, roles: current_portal_roles
    )
  end

  def operate
    values = params.require(:operation)
    id = params[:id]

    case params[:action_name]
    when "assign"
      manager.assign!(
        ticket_id: id,
        **values.permit(:group_id, :assignee_id, :rationale).to_h.symbolize_keys
      )
    when "transition"
      manager.transition!(
        ticket_id: id,
        **values.permit(:status, :rationale).to_h.symbolize_keys
      )
    when "investigate"
      manager.investigate!(
        ticket_id: id,
        **values.permit(
          :root_cause, :workaround, :permanent_resolution, :rationale
        ).to_h.symbolize_keys
      )
    when "correlate", "unlink_incident"
      operation = params[:action_name] == "correlate" ? :correlate! : :unlink_incident!

      manager.public_send(
        operation,
        ticket_id: id,
        **values.permit(:incident_id, :rationale).to_h.symbolize_keys
      )
    when "link_ci", "unlink_ci"
      operation = params[:action_name] == "link_ci" ? :link_ci! : :unlink_ci!

      manager.public_send(
        operation,
        ticket_id: id,
        **values.permit(:ci_id, :rationale).to_h.symbolize_keys
      )
    when "comment"
      manager.add_comment!(ticket_id: id, body: values[:body])
    when "register_error"
      error_manager.register!(
        ticket_id: id,
        **values.permit(
          :title, :description, :workaround, :rationale
        ).to_h.symbolize_keys
      )
    else
      raise ActiveRecord::RecordNotFound
    end

    redirect_to enterprise_problem_path(id),
                notice: "Problem operation completed.",
                status: :see_other
  end

  def known_error_operation
    values = params.require(:operation).permit(:status, :rationale)

    error_manager.transition!(
      error_id: params[:id],
      **values.to_h.symbolize_keys
    )

    redirect_to enterprise_known_errors_path,
                notice: "Known error status updated.",
                status: :see_other
  end

  private

  def require_problem_read
    head :forbidden unless portal_can?(:itsm_read)
  end

  def require_problem_manage
    head :forbidden unless portal_can?(:itsm_manage)
  end

  def manager
    Itsm::ProblemManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end

  def error_manager
    Itsm::KnownErrorManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end

  def page_number
    params[:page].to_i.clamp(1, 10000)
  end

  def access_denied
    head :forbidden
  end

  def not_found
    head :not_found
  end

  def operation_rejected(error)
    Rails.logger.warn("Problem operation rejected: #{error.class}")

    redirect_to enterprise_problems_path,
                alert: "Operation rejected. Review the supplied values and workflow requirements.",
                status: :see_other
  end
end
