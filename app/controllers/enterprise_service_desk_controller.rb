class EnterpriseServiceDeskController < ApplicationController
  before_action :require_desk_read
  before_action :require_desk_manage, only: %i[
    group_operation membership_operation
    register_policy policy_operation
  ]

  rescue_from Itsm::AccessDenied, with: :access_denied
  rescue_from ActiveRecord::RecordNotFound, with: :not_found

  rescue_from Itsm::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              ActionController::ParameterMissing,
              ArgumentError,
              with: :operation_rejected

  PAGE_SIZE = 25

  def index
    @summary = Itsm::ServiceDeskSummary.call(
      actor: current_user,
      roles: current_portal_roles
    )

    @groups = ItsmAssignmentGroup.order(:name)
  end

  def queues
    scope = ItsmTicket.includes(:itsm_assignment_group)
    @queue = params[:queue].to_s

    case @queue
    when "mine"
      scope = scope.where(assigned_to_id: current_user.id)
    when "unassigned"
      scope = scope.where(itsm_assignment_group_id: nil)
    when "group"
      group = ItsmAssignmentGroup.find(identifier(params[:group_id]))
      scope = scope.where(itsm_assignment_group_id: group.id)
    when "all"
      # Include historical records.
    else
      @queue = "outstanding"
    end

    unless @queue == "all"
      scope = scope.where.not(status: %w[Resolved Closed Cancelled])
    end

    if %w[Incident ServiceRequest Problem].include?(params[:ticket_type])
      scope = scope.where(ticket_type: params[:ticket_type])
    end

    if %w[P1 P2 P3 P4].include?(params[:priority])
      scope = scope.where(priority: params[:priority])
    end

    @groups = ItsmAssignmentGroup.order(:name)
    @tickets = paginate(scope.order(:priority, opened_at: :desc))
  end

  def groups
    @groups = ItsmAssignmentGroup.order(:name)
    @memberships = ItsmGroupMembership.includes(
      :user, :itsm_assignment_group
    ).order(:itsm_assignment_group_id, :user_id)

    @users = User.order(:username) if portal_can?(:itsm_manage)
  end

  def policies
    @policies = ItsmSlaPolicy.order(:ticket_type, :priority, :id)
  end

  def escalations
    @now = Time.current

    scope = ItsmSlaMeasurement.includes(
      :itsm_ticket, :itsm_sla_policy
    )

    @filter = params[:filter].presence || "open"

    case @filter
    when "all"
      # Include historical measurements.
    when "met"
      scope = scope.where(status: "Met")
    when "breached"
      scope = scope.where(status: "Breached")
    when "warning"
      scope = scope.where(status: "Running").where(
        "due_at > ? AND started_at + (due_at - started_at) * 0.8 <= ?",
        @now, @now
      )
    else
      @filter = "open"
      scope = scope.where(
        status: %w[Running Breached],
        completed_at: nil
      )
    end

    @measurements = paginate(scope.order(:due_at, :id))
  end

  def audit
    @events = paginate(
      ItsmAdministrationEvent.includes(:actor).recent
    )
  end

  def group_operation
    values = params.require(:operation).permit(:active, :rationale)

    assignment_governance.configure_group!(
      group_id: identifier(params[:id]),
      active: boolean(values.fetch(:active)),
      rationale: values.fetch(:rationale)
    )

    redirect_to service_desk_groups_path,
                notice: "Assignment group updated.",
                status: :see_other
  end

  def membership_operation
    values = params.require(:operation).permit(
      :user_id, :membership_role, :active, :rationale
    )

    assignment_governance.configure_membership!(
      group_id: identifier(params[:id]),
      user_id: identifier(values.fetch(:user_id)),
      membership_role: values.fetch(:membership_role),
      active: boolean(values.fetch(:active)),
      rationale: values.fetch(:rationale)
    )

    redirect_to service_desk_groups_path,
                notice: "Support membership updated.",
                status: :see_other
  end

  def register_policy
    values = params.require(:policy).permit(
      :code, :name, :ticket_type, :priority,
      :response_minutes, :resolution_minutes, :rationale
    )

    sla_governance.register!(
      code: values.fetch(:code),
      name: values.fetch(:name),
      ticket_type: values.fetch(:ticket_type),
      priority: values.fetch(:priority),
      response_minutes: duration(values.fetch(:response_minutes)),
      resolution_minutes: duration(values.fetch(:resolution_minutes)),
      rationale: values.fetch(:rationale)
    )

    redirect_to service_desk_policies_path,
                notice: "Inactive SLA policy registered.",
                status: :see_other
  end

  def policy_operation
    values = params.require(:operation).permit(:active, :rationale)

    sla_governance.configure_status!(
      policy_id: identifier(params[:id]),
      active: boolean(values.fetch(:active)),
      rationale: values.fetch(:rationale)
    )

    redirect_to service_desk_policies_path,
                notice: "SLA policy status updated.",
                status: :see_other
  end

  private

  def require_desk_read
    Itsm::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def require_desk_manage
    Itsm::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      manage: true
    )
  end

  def assignment_governance
    Itsm::AssignmentGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def sla_governance
    Itsm::SlaGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def identifier(value)
    number = Integer(value.to_s, 10)

    unless number.between?(1, 9_223_372_036_854_775_807)
      raise ArgumentError, "Invalid identifier"
    end

    number
  end

  def duration(value)
    number = Integer(value.to_s, 10)

    unless number.between?(1, 525_600)
      raise ArgumentError, "Invalid SLA duration"
    end

    number
  end

  def boolean(value)
    case value.to_s
    when "true", "1"
      true
    when "false", "0"
      false
    else
      raise ArgumentError, "Invalid Boolean"
    end
  end

  def paginate(scope)
    @page = params[:page].to_i.clamp(1, 10_000)
    @total = scope.count
    @pages = [ (@total.to_f / PAGE_SIZE).ceil, 1 ].max

    scope.offset((@page - 1) * PAGE_SIZE).limit(PAGE_SIZE)
  end

  def access_denied
    head :forbidden
  end

  def not_found
    head :not_found
  end

  def operation_rejected
    redirect_to enterprise_service_desk_path,
                alert: "Operation rejected. Review the supplied values and governance requirements.",
                status: :see_other
  end
end
