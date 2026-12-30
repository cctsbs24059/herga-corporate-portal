class EnterpriseCyberComplianceController < ApplicationController
  before_action :authorize_read!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique,
              Cybersecurity::ComplianceManagement::WorkflowConflict,
              Cybersecurity::VulnerabilityManagement::WorkflowConflict,
              JSON::ParserError do |error|
    redirect_to enterprise_cyber_compliance_index_path,
      alert: error.message, status: :see_other
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @baselines = CyberSecurityBaseline
      .includes(:cyber_compliance_rules)
      .order(code: :asc, version: :desc).limit(100)

    @runs = CyberComplianceRun
      .includes(:cyber_security_baseline)
      .order(assessed_at: :desc, id: :desc).limit(100)

    @can_approve = allowed?(:approve)
    @can_manage = allowed?(:manage)

    @report = {
      baselines: CyberSecurityBaseline.count,
      approved_baselines: CyberSecurityBaseline.approved.count,
      compliance_rules: CyberComplianceRule.count,
      assessment_runs: CyberComplianceRun.count
    }
  end

  def show
    response.headers["Cache-Control"] = "no-store"

    @run = CyberComplianceRun.find(params[:id])

    @results = @run.cyber_compliance_results
      .includes(:cyber_compliance_rule,
        :cmdb_configuration_item,
        :cyber_compliance_events)
      .order(:id)
      .paginate(page: params[:page], per_page: 25)

    @distribution = @run.cyber_compliance_results
      .group(:status).count

    @can_manage = allowed?(:manage)
    @users = User.order(:id) if @can_manage
  end

  def operate
    case params[:operation]
    when "register_baseline"
      management.register_baseline!(
        code: params[:code],
        name: params[:name],
        description: params[:description]
      )

    when "add_rule"
      management.add_rule!(
        baseline_id: params[:baseline_id],
        code: params[:code],
        title: params[:title],
        resource_type: params[:resource_type],
        property_path: params[:property_path],
        operator: params[:operator],
        expected_value: JSON.parse(
          params[:expected_value].to_s, max_nesting: 5
        ),
        severity: params[:severity],
        remediation_guidance: params[:remediation_guidance],
        maximum_age_days: params[:maximum_age_days]
      )

    when "approve"
      management.approve!(
        baseline_id: params[:baseline_id],
        rationale: params[:rationale]
      )

    when "assess"
      run = management.assess!(
        baseline_id: params[:baseline_id]
      )

      return redirect_to enterprise_cyber_compliance_path(run),
        notice: "Compliance assessment completed",
        status: :see_other

    when "register_finding"
      management.register_finding!(
        result_id: params[:result_id],
        owner_id: params[:owner_id],
        due_at: params[:due_at]
      )

    else
      return head :bad_request
    end

    redirect_to enterprise_cyber_compliance_index_path,
      notice: "Compliance operation completed",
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

  def allowed?(permission)
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )

    true
  rescue Cybersecurity::Authorization::AccessDenied
    false
  end

  def management
    Cybersecurity::ComplianceManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end
end
