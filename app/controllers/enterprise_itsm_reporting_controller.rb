class EnterpriseItsmReportingController < ApplicationController
  before_action :require_reporting_access

  rescue_from Itsm::AccessDenied, with: :access_denied
  rescue_from ActiveRecord::RecordNotFound, with: :not_found
  rescue_from ArgumentError, with: :invalid_request

  PAGE_SIZE = 25

  def index
    @days = Integer(params.fetch(:days, 30).to_s, 10)

    @report = Itsm::ManagementReporting.new(
      actor: current_user,
      roles: current_portal_roles
    ).call(days: @days)

    @groups = ItsmAssignmentGroup.order(:name)
  end

  def ticket_impact
    @ticket = ItsmTicket.find(identifier(params[:id]))

    @depth = Integer(params.fetch(:depth, 3).to_s, 10)

    @impact = Itsm::TicketImpactAnalysis.new(
      actor: current_user,
      roles: current_portal_roles
    ).call(
      ticket_id: @ticket.id,
      depth: @depth
    )
  end

  def configuration_history
    @ticket_type = params[:ticket_type].presence

    @history = Itsm::ConfigurationItemHistory.new(
      actor: current_user,
      roles: current_portal_roles
    ).call(
      ci_id: identifier(params[:id]),
      ticket_type: @ticket_type
    )

    @ci = @history.fetch(:configuration_item)

    @page = params[:page].to_i.clamp(1, 10_000)
    @total = @history.fetch(:total)
    @pages = [ (@total.to_f / PAGE_SIZE).ceil, 1 ].max

    @tickets = @history.fetch(:tickets)
                       .offset((@page - 1) * PAGE_SIZE)
                       .limit(PAGE_SIZE)
  end

  def exposures
    @depth = Integer(params.fetch(:depth, 2).to_s, 10)

    @exposure = Itsm::BusinessServiceExposure.new(
      actor: current_user,
      roles: current_portal_roles
    ).call(depth: @depth)
  end

  private

  def require_reporting_access
    Itsm::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def identifier(value)
    id = Integer(value.to_s, 10)

    unless id.between?(1, 9_223_372_036_854_775_807)
      raise ArgumentError, "Invalid identifier"
    end

    id
  end

  def access_denied
    head :forbidden
  end

  def not_found
    head :not_found
  end

  def invalid_request
    head :bad_request
  end
end
