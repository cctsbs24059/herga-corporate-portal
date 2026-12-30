class EnterpriseChangeReportingController < ApplicationController
  before_action :authorize_read!

  rescue_from Changes::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from Changes::WorkflowConflict,
    ActiveRecord::RecordInvalid,
    ActiveRecord::RecordNotUnique do |error|
      redirect_to enterprise_change_reporting_path,
        alert: error.message,
        status: :see_other
    end

  def index
    @report = reporting.call(days: params[:days].presence || 30)

    @recent_reviews = EnterpriseImplementationReview
      .includes(:reviewed_by, :change_request, :enterprise_release)
      .recent.limit(25)

    @recent_closures = EnterpriseGovernanceClosure
      .includes(:closed_by, :change_request, :enterprise_release)
      .order(closed_at: :desc, id: :desc).limit(25)
  end

  def export
    send_data reporting.csv(days: params[:days].presence || 30),
      filename: "HERGA_Change_Release_Report_#{Date.current}.csv",
      type: "text/csv; charset=utf-8",
      disposition: "attachment"
  end

  def review
    subject_type = valid_type!
    id = valid_id!(params[:id])

    governance.review!(
      subject_type: subject_type,
      id: id,
      objective_result: params[:objective_result],
      service_impact: params[:service_impact],
      summary: params[:summary],
      verification_evidence: params[:verification_evidence],
      lessons_learned: params[:lessons_learned],
      corrective_actions: params[:corrective_actions],
      recovery_disposition: params[:recovery_disposition]
    )

    redirect_to subject_path(subject_type, id),
      notice: "Post-implementation review recorded",
      status: :see_other
  end

  def close
    subject_type = valid_type!
    id = valid_id!(params[:id])

    governance.close!(
      subject_type: subject_type,
      id: id,
      review_id: valid_id!(params[:review_id]),
      rationale: params[:rationale]
    )

    redirect_to subject_path(subject_type, id),
      notice: "Formal governance closure recorded",
      status: :see_other
  end

  private

  def authorize_read!
    Changes::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: :change_read
    )
  end

  def reporting
    Changes::ManagementReporting.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def governance
    Changes::ReviewGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def valid_type!
    value = params[:subject_type].to_s

    raise ActiveRecord::RecordNotFound unless
      %w[change release].include?(value)

    value
  end

  def valid_id!(value)
    text = value.to_s

    unless text.match?(/\A[1-9]\d{0,18}\z/) &&
           text.to_i <= 9223372036854775807
      raise ActiveRecord::RecordNotFound
    end

    text.to_i
  end

  def subject_path(type, id)
    type == "change" ?
      enterprise_change_path(id) :
      enterprise_release_path(id)
  end
end
