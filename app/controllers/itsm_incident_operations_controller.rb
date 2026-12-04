class ItsmIncidentOperationsController < ApplicationController
  before_action -> { require_portal_permission(:itsm_manage) }

  rescue_from Itsm::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Itsm::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              ActiveRecord::StaleObjectError,
              ActionController::ParameterMissing,
              ArgumentError do |error|

    Rails.logger.warn(
      "ITSM operation rejected: #{error.class.name}"
    )

    destination = @ticket_id ?
      enterprise_itsm_incident_path(@ticket_id) :
      new_enterprise_itsm_incident_path

    redirect_to destination,
      alert: "Operation rejected. Review the supplied values and workflow requirements.",
      status: :see_other
  end

  def create
    values = params.require(:incident).permit(
      :short_description,
      :description,
      :impact,
      :urgency,
      :requested_by_id,
      :category_id,
      :business_service_id,
      :detected_at,
      :symptoms
    )

    ticket = manager.register!(
      short_description: values[:short_description],
      description: values[:description],
      impact: values[:impact],
      urgency: values[:urgency],
      requested_by_id: optional_id(values[:requested_by_id]),
      category_id: optional_id(values[:category_id]),
      business_service_id: optional_id(values[:business_service_id]),
      detected_at: parse_time(values[:detected_at]),
      symptoms: values[:symptoms]
    )

    redirect_to enterprise_itsm_incident_path(ticket.id),
      notice: "Incident registered successfully.",
      status: :see_other
  end

  def transition
    values = operation_params(:status, :rationale, :resolution_summary)

    manager.transition!(
      ticket_id: ticket_id,
      status: values[:status],
      rationale: values[:rationale],
      resolution_summary: values[:resolution_summary]
    )

    success("Incident status updated.")
  end

  def priority
    values = operation_params(:impact, :urgency, :rationale)

    manager.reprioritize!(
      ticket_id: ticket_id,
      impact: values[:impact],
      urgency: values[:urgency],
      rationale: values[:rationale]
    )

    success("Incident priority updated.")
  end

  def major
    values = operation_params(:major_incident, :rationale)

    unless %w[true false].include?(values[:major_incident])
      raise ArgumentError, "Invalid major incident designation"
    end

    manager.designate_major!(
      ticket_id: ticket_id,
      major_incident: values[:major_incident] == "true",
      rationale: values[:rationale]
    )

    success("Major incident designation updated.")
  end

  def assign
    values = operation_params(:group_id, :assignee_id, :rationale)

    manager.assign!(
      ticket_id: ticket_id,
      group_id: valid_id!(values[:group_id]),
      assignee_id: optional_id(values[:assignee_id]),
      rationale: values[:rationale]
    )

    success("Incident assignment updated.")
  end

  def comment
    values = operation_params(:body, :visibility)

    manager.add_comment!(
      ticket_id: ticket_id,
      body: values[:body],
      visibility: values[:visibility]
    )

    success("Communication recorded.")
  end

  def link_ci
    values = operation_params(
      :ci_id, :relationship_type, :rationale
    )

    manager.link_ci!(
      ticket_id: ticket_id,
      ci_id: valid_id!(values[:ci_id]),
      relationship_type: values[:relationship_type],
      rationale: values[:rationale]
    )

    success("Configuration item linked.")
  end

  def unlink_ci
    values = operation_params(:ci_id, :rationale)

    manager.unlink_ci!(
      ticket_id: ticket_id,
      ci_id: valid_id!(values[:ci_id]),
      rationale: values[:rationale]
    )

    success("Configuration item association removed.")
  end

  private

  def manager
    @manager ||= Itsm::IncidentManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def operation_params(*keys)
    ticket_id
    params.require(:operation).permit(*keys)
  end

  def ticket_id
    @ticket_id ||= valid_id!(params[:id])
  end

  def valid_id!(value)
    text = value.to_s

    unless text.match?(/\A[1-9]\d{0,18}\z/) &&
           text.to_i <= 9_223_372_036_854_775_807
      raise ActiveRecord::RecordNotFound
    end

    text.to_i
  end

  def optional_id(value)
    value.present? ? valid_id!(value) : nil
  end

  def parse_time(value)
    return nil if value.blank?

    Time.zone.parse(value.to_s) ||
      raise(ArgumentError, "Invalid detection time")
  end

  def success(message)
    redirect_to enterprise_itsm_incident_path(ticket_id),
      notice: message,
      status: :see_other
  end
end
