class EnterpriseMonitoringAdminController < ApplicationController
  rescue_from EnterpriseMonitoring::Authorization::AccessDenied do
    head :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    head :not_found
  end

  rescue_from EnterpriseMonitoring::Management::WorkflowConflict,
              EnterpriseMonitoring::TelemetryIngestion::ImportError,
              ActiveRecord::RecordInvalid,
              ArgumentError do |error|
    redirect_to enterprise_monitoring_admin_path,
                alert: error.message,
                status: :see_other
  end

  before_action :authorise_read

  def index
    response.headers["Cache-Control"] = "no-store"

    @profiles = EnterpriseMonitoringProfile.order(:code)

    @profile = @profiles.find_by(id: params[:profile_id])

    @targets = if @profile
      @profile.enterprise_monitoring_targets.includes(
        :cmdb_configuration_item
      ).order(:id).paginate(page: params[:page], per_page: 25)
    else
      EnterpriseMonitoringTarget.none
        .paginate(page: params[:page], per_page: 25)
    end

    @can_manage = permitted?(:manage)
    @can_approve = permitted?(:approve)

    @candidates = []

    if @profile&.active? &&
       %w[Connectivity Availability].include?(@profile.monitoring_type)

      @candidates = bulk.preview(profile_id: @profile.id)
    end

    @telemetry_count = EnterpriseTelemetrySample.count

    @telemetry_platforms = EnterpriseTelemetrySample
      .group(:platform).count

    @latest_samples = EnterpriseTelemetrySample.includes(
      enterprise_monitoring_target: :cmdb_configuration_item
    ).order(observed_at: :desc, id: :desc).limit(25)
  end

  def operate
    operation = params[:operation].to_s
    profile_id = params[:profile_id]

    case operation
    when "register_profile"
      profile = management.register_profile!(
        code: params[:code],
        name: params[:name],
        monitoring_type: params[:monitoring_type],
        description: params[:description],
        maximum_age_seconds: params[:maximum_age_seconds]
      )

      profile_id = profile.id

    when "activate"
      management.activate!(
        profile_id: profile_id,
        rationale: params[:rationale]
      )

    when "deactivate"
      management.deactivate!(
        profile_id: profile_id,
        rationale: params[:rationale]
      )

    when "authorise_target"
      management.authorise_target!(
        profile_id: profile_id,
        configuration_item_id: params[:configuration_item_id],
        rationale: params[:rationale]
      )

    when "revoke_target"
      target = management.revoke_target!(
        target_id: params[:target_id],
        rationale: params[:rationale]
      )

      profile_id = target.enterprise_monitoring_profile_id

    when "bulk_authorise"
      bulk.authorise!(
        profile_id: profile_id,
        configuration_item_ids: params[:configuration_item_ids],
        rationale: params[:rationale]
      )

    when "import_latest"
      observation = management.import_latest!(
        target_id: params[:target_id]
      )

      profile_id = observation.enterprise_monitoring_target
        .enterprise_monitoring_profile_id

    when "queue_synchronisation"
      authorise!(:manage)

      profile = EnterpriseMonitoringProfile.find(profile_id)

      unless profile.active? &&
        %w[Connectivity Availability].include?(profile.monitoring_type)
        raise EnterpriseMonitoring::Management::WorkflowConflict,
          "Profile is not eligible for historical synchronisation"
      end

      job = EnterpriseMonitoringSyncJob.perform_later(
        profile.id, current_user.id
      )

      raise EnterpriseMonitoring::Management::WorkflowConflict,
        "Background job could not be enqueued" unless
          job && job.successfully_enqueued?

    when "import_telemetry"
      authorise!(:manage)

      upload = params[:telemetry_file]

      unless upload.respond_to?(:read) && upload.respond_to?(:size)
        raise EnterpriseMonitoring::TelemetryIngestion::ImportError,
          "Telemetry JSON file required"
      end

      if upload.size >
         EnterpriseMonitoring::TelemetryIngestion::MAX_BYTES
        raise EnterpriseMonitoring::TelemetryIngestion::ImportError,
          "Telemetry file exceeds size limit"
      end

      target = EnterpriseMonitoringTarget.find(params[:target_id])

      EnterpriseMonitoring::TelemetryIngestion.new(
        actor: current_user,
        roles: current_portal_roles
      ).import!(
        target_id: target.id,
        content: upload.read
      )

      profile_id = target.enterprise_monitoring_profile_id

    else
      return head :bad_request
    end

    redirect_to enterprise_monitoring_admin_path(
      profile_id: profile_id
    ), notice: "Monitoring operation accepted",
       status: :see_other
  end

  private

  def authorise_read
    authorise!(:read)
  end

  def authorise!(permission)
    EnterpriseMonitoring::Authorization.authorize!(
      actor: current_user,
      roles: current_portal_roles,
      permission: permission
    )
  end

  def permitted?(permission)
    authorise!(permission)
    true
  rescue EnterpriseMonitoring::Authorization::AccessDenied
    false
  end

  def management
    EnterpriseMonitoring::Management.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def bulk
    EnterpriseMonitoring::BulkManagement.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end
end
