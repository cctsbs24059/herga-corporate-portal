class EnterpriseGrcAssuranceController < ApplicationController
  before_action :authorize_read

  rescue_from Grc::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Grc::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do |error|
    redirect_to enterprise_grc_assurance_index_path,
      alert: error.is_a?(ActiveRecord::RecordNotUnique) ?
        "Duplicate record rejected" : error.message,
      status: :see_other
  end

  def index
    @report = Grc::AssuranceReporting.new(
      actor: current_user, roles: current_portal_roles
    ).call

    @plans = GrcControlTestPlan.includes(:grc_control, :tester)
      .order(created_at: :desc).limit(100)

    @tests = GrcControlTest.recent
      .includes(:grc_assurance_review).limit(100)

    @findings = GrcFinding.recent
      .includes(:grc_control, :owner).limit(100)

    @controls = GrcControl.where.not(status: "Retired").order(:name)
    @users = User.order(:id)
  end

  def show
    @finding = GrcFinding.find(params[:id])
    @actions = @finding.grc_remediation_actions.order(:id)
    @users = User.order(:id)

    @retests = GrcControlTest
      .joins(:grc_control_test_plan, :grc_assurance_review)
      .where(grc_control_test_plans: {
        grc_control_id: @finding.grc_control_id
      })
      .where(grc_assurance_reviews: { decision: "Approved" })
      .where(result: "Effective").recent.limit(100)

    @events = GrcAssuranceEvent.where(grc_finding_id: @finding.id)
      .recent.limit(100)
  end

  def operate
    case params[:operation]
    when "plan"
      manager.plan!(**fields(
        :control_id, :tester_id, :name, :frequency,
        :objective, :procedure, :sampling_method,
        :success_criteria, :next_test_at
      ))
    when "approve_plan"
      manager.approve_plan!(**fields(:id, :rationale))
    when "retire_plan"
      manager.retire_plan!(**fields(:id, :rationale))
    when "execute"
      manager.execute!(**fields(
        :plan_id, :period_start, :period_end,
        :population_size, :sample_size, :exception_count,
        :result, :evidence, :conclusion, :limitations
      ))
    when "review"
      manager.review!(**fields(
        :id, :decision, :rationale, :severity,
        :finding_title, :finding_description, :finding_due_at
      ))
    when "analyse"
      manager.analyse_finding!(**fields(:id, :root_cause))
    when "remediation"
      manager.remediation!(**fields(
        :id, :assigned_to_id, :description,
        :success_criteria, :due_at
      ))
    when "complete"
      manager.complete_action!(**fields(:id, :evidence))
    when "close"
      manager.close_finding!(**fields(:id, :retest_id, :rationale))
    else
      return head :bad_request
    end

    redirect_to enterprise_grc_assurance_index_path,
      notice: "Assurance governance operation completed",
      status: :see_other
  end

  private

  def fields(*keys)
    keys.index_with { |key| params[key] }
  end

  def manager
    Grc::AssuranceManagement.new(
      actor: current_user, roles: current_portal_roles
    )
  end

  def authorize_read
    Grc::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :grc_read
    )
  end
end
