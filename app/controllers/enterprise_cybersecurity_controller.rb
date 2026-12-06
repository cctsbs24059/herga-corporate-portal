class EnterpriseCybersecurityController < ApplicationController
  before_action :authorize_read!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              Cybersecurity::VulnerabilityManagement::WorkflowConflict do |error|
    redirect_to enterprise_cybersecurity_index_path,
                alert: error.message,
                status: :see_other
  end

  def index
    @report = Cybersecurity::Reporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    @findings = CyberFinding.recent.includes(
      :cyber_vulnerability, :owner, :cmdb_configuration_item
    ).limit(100)

    @vulnerabilities = CyberVulnerability.order(
      created_at: :desc
    ).limit(100)

    @can_manage = (
      Array(current_portal_roles).map(&:to_sym) &
      Cybersecurity::Authorization::PERMISSIONS.fetch(:manage)
    ).any?
  end

  def show
    @finding = CyberFinding.find(params[:id])
    @events = @finding.cyber_finding_events.order(
      occurred_at: :desc, id: :desc
    )
  end

  def new
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :manage
    )
    @users = User.order(:id)
    @vulnerabilities = CyberVulnerability.order(:reference)
  end

  def create
    case params[:operation]
    when "vulnerability"
      management.register_vulnerability!(
        reference: params[:reference],
        title: params[:title],
        description: params[:description],
        remediation_guidance: params[:remediation_guidance],
        cvss_score: params[:cvss_score].presence,
        severity: params[:severity].presence || "Medium"
      )
    when "finding"
      management.register_finding!(
        vulnerability_id: params[:vulnerability_id],
        configuration_item_id: params[:configuration_item_id],
        owner_id: params[:owner_id],
        priority: params[:priority],
        evidence: params[:evidence],
        due_at: params[:due_at]
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_cybersecurity_index_path,
                notice: "Cybersecurity record registered",
                status: :see_other
  end

  def operate
    case params[:operation]
    when "confirm"
      management.confirm!(
        id: params[:id], rationale: params[:rationale]
      )
    when "remediate"
      management.begin_remediation!(
        id: params[:id], rationale: params[:rationale]
      )
    when "submit_remediation"
      management.submit_remediation!(
        id: params[:id], evidence: params[:evidence]
      )
    when "verify"
      management.verify!(
        id: params[:id],
        result: params[:result],
        evidence: params[:evidence]
      )
    when "reopen"
      management.reopen!(
        id: params[:id],
        evidence: params[:evidence],
        due_at: params[:due_at]
      )
    when "request_exception"
      management.request_exception!(
        id: params[:id],
        rationale: params[:rationale]
      )
    when "decide_exception"
      management.decide_exception!(
        id: params[:id],
        decision: params[:decision],
        rationale: params[:rationale],
        expires_at: params[:expires_at]
      )
    when "revoke_exception"
      management.revoke_exception!(
        id: params[:id],
        rationale: params[:rationale]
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

    redirect_to enterprise_cybersecurity_path(params[:id]),
                notice: "Finding updated",
                status: :see_other
  end

  private

  def authorize_read!
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :read
    )
  end

  def management
    Cybersecurity::VulnerabilityManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end
end
