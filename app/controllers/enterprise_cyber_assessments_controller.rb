class EnterpriseCyberAssessmentsController < ApplicationController
  before_action :authorise_read!

  rescue_from Cybersecurity::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Cybersecurity::AssessmentManagement::ImportError,
              Cybersecurity::VulnerabilityManagement::WorkflowConflict,
              ActiveRecord::RecordInvalid,
              ActiveRecord::RecordNotUnique do |error|
    redirect_to enterprise_cyber_assessments_path,
                alert: error.message,
                status: :see_other
  end

  def index
    response.headers["Cache-Control"] = "no-store"

    @report = Cybersecurity::AssessmentReporting.new(
      actor: current_user,
      roles: current_portal_roles
    ).call

    @scanners = CyberScanner.order(:name).limit(100)
    @assessments = CyberAssessmentRun.recent.limit(100)
  end

  def show
    response.headers["Cache-Control"] = "no-store"

    @assessment = CyberAssessmentRun.find(params[:id])

    @observations = @assessment.cyber_security_observations
      .order(:id).paginate(page: params[:page], per_page: 25)

    @users = User.order(:id)
  end

  def operate
    case params[:operation]
    when "register_scanner"
      management.register_scanner!(
        code: params[:code],
        name: params[:name],
        provider: params[:provider],
        description: params[:description]
      )
    when "activate", "deactivate"
      management.activate!(
        scanner_id: params[:scanner_id],
        active: params[:operation] == "activate",
        rationale: params[:rationale]
      )
    when "authorise_target"
      management.authorise_target!(
        scanner_id: params[:scanner_id],
        configuration_item_id: params[:configuration_item_id],
        rationale: params[:rationale]
      )
    when "revoke_target"
      management.revoke_target!(
        target_id: params[:target_id],
        rationale: params[:rationale]
      )
    when "import"
      file = params[:assessment_file]

      unless file.respond_to?(:read) &&
             file.respond_to?(:size) &&
             file.size <=
               Cybersecurity::AssessmentManagement::MAX_BYTES
        return head :bad_request
      end

      management.import!(
        scanner_id: params[:scanner_id],
        format: params[:assessment_format].presence || "Generic",
        assessed_at: params[:assessed_at],
        content: file.read(
          Cybersecurity::AssessmentManagement::MAX_BYTES + 1
        )
      )
    when "reconcile"
      management.reconcile!(
        observation_id: params[:observation_id]
      )
    when "register_finding"
      management.register_finding!(
        observation_id: params[:observation_id],
        owner_id: params[:owner_id],
        due_at: params[:due_at]
      )
    else
      return head :bad_request
    end

    redirect_to enterprise_cyber_assessments_path,
                notice: "Assessment operation completed",
                status: :see_other
  end

  private

  def authorise_read!
    Cybersecurity::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :read
    )
  end

  def management
    Cybersecurity::AssessmentManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end
end
