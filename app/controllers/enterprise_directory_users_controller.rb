# frozen_string_literal: true

class EnterpriseDirectoryUsersController < ApplicationController
  protect_from_forgery with: :exception

  before_action :require_portal_administrator

  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action -> {
    require_portal_permission(:directory_discover)
  }, only: %i[start_discovery cancel_discovery]

  before_action :prevent_sensitive_response_caching

  INVENTORY_FILTERS = %i[
    domain_id
    page
    per_page
    status
    discovery_status
    account_type
    account_enabled
    account_locked
    account_expired
    password_expired
    password_never_expires
    password_change_required
    password_not_required
    smartcard_required
  ].freeze

  rescue_from ActiveDirectory::DiscoveryRunStarter::StarterError,
              ActiveDirectory::DiscoveryRunCancellation::CancellationError,
              with: :render_execution_failure

  rescue_from ActiveRecord::RecordNotFound,
              with: :render_not_found

  rescue_from DirectoryUsers::InventoryQuery::QueryError,
              DirectoryUsers::ProfileQuery::QueryError,
              DirectoryUsers::DiscoveryControl::ConfigurationError,
              ActionController::BadRequest,
              with: :render_invalid_request

  rescue_from DirectoryUsers::DiscoveryControl::ActorError,
              with: :render_forbidden

  rescue_from ActiveDirectory::DiscoveryRunStarter::ActiveRunError,
              ActiveDirectory::DiscoveryRunCancellation::StateError,
              with: :render_execution_conflict

  rescue_from ActiveDirectory::DiscoveryRunStarter::DiscoveryDisabledError,
              with: :render_invalid_request

  rescue_from DirectoryUsers::DiscoveryControl::SubmissionError,
              with: :render_submission_uncertainty


  def index
    @heading = "Enterprise Directory Users"

    @filters = inventory_filters

    query = DirectoryUsers::InventoryQuery.new(**@filters)

    @users = query.paginated

    @statistics = query.statistics

    @security_statistics = query.security_statistics

    @account_type_statistics = query.account_type_statistics

    @domains = DirectoryDomain.order(:dns_name)

    @can_discover_directory = portal_can?(:directory_discover)
  end

  def show
    @heading = "Directory User Profile"

    query = DirectoryUsers::ProfileQuery.new(
      id: params[:id]
    )

    @user = query.call

    @domain = @user.directory_domain

    @forest = @domain.directory_forest

    @account_type = query.account_type(@user)

    @security_attributes = query.security_attributes(@user)

    @discovery_provenance = query.discovery_provenance(@user)

    # Stage 5g WP4 - Persisted user membership observations
    @enterprise_group_memberships = DirectoryGroupMembership.active.resolved
      .where(member_directory_user_id: @user.id)
      .includes(directory_group: :directory_domain)
      .order(:membership_type, :id)
      .paginate(page: bounded_page(:group_page), per_page: 25)

    @group_membership_collected = @enterprise_group_memberships.any?
  end

  def discovery_history
    @heading = "Enterprise User Discovery History"

    control = discovery_control

    @available_domains = control.available_domains
    @history_domains = DirectoryDomain.order(:dns_name)
    @selected_domain_id = optional_domain_id

    @discovery_runs = control.history(
      domain_id: optional_domain_id
    ).includes(
      :directory_domain,
      :directory_forest
    ).paginate(
      page: bounded_page(:page),
      per_page: 25
    )

    @can_discover_directory = portal_can?(:directory_discover)
  end

  def discovery_status
    @heading = "User Discovery Execution"

    @discovery_run = discovery_control.find_run(
      run_id: params[:id]
    )

    @domain = @discovery_run.directory_domain

    @forest = @discovery_run.directory_forest

    @events = DirectoryDiscoveryEvent.where(
      directory_discovery_run_id: @discovery_run.id
    ).order(
      occurred_at: :desc,
      id: :desc
    ).paginate(
      page: bounded_page(:event_page),
      per_page: 50
    )

    @can_cancel_discovery =
      portal_can?(:directory_discover) &&
      (@discovery_run.pending? || @discovery_run.running?)
  end

  def start_discovery
    require_mutation_method!

    run = discovery_control.start(
      domain_id: params[:directory_domain_id]
    )

    respond_to do |format|
      format.html do
        redirect_to(
          "/enterprise_directory_users/discovery_history",
          notice: "User discovery execution #{run.id} was submitted.",
          status: :see_other
        )
      end

      format.json do
        render json: {
          execution_id: run.id,
          discovery_type: "Users",
          submission: "Accepted"
        }, status: :accepted
      end
    end
  end

  def cancel_discovery
    require_mutation_method!

    run = discovery_control.cancel(run_id: params[:id])

    respond_to do |format|
      format.html do
        redirect_to(
          "/enterprise_directory_users/discovery_status/#{run.id}",
          notice: "User discovery execution #{run.id} was cancelled.",
          status: :see_other
        )
      end

      format.json do
        render json: {
          execution_id: run.id,
          status: run.status
        }, status: :ok
      end
    end
  end

  private

  def discovery_control
    @discovery_control ||= DirectoryUsers::DiscoveryControl.new(
      actor: current_user
    )
  end

  def inventory_filters
    filters = {
      search: params[:q]
    }

    INVENTORY_FILTERS.each do |attribute|
      filters[attribute] = params[attribute]
    end

    filters
  end

  def optional_domain_id
    value = params[:domain_id]

    return nil if value.nil? || value == ""

    value
  end

  def bounded_page(attribute)
    value = params[attribute]

    return 1 if value.nil? || value == ""

    unless value.is_a?(String) &&
           value.valid_encoding? &&
           value.ascii_only? &&
           value.bytesize.between?(1, 5) &&
           value.match?(/\A[0-9]+\z/)
      raise ActionController::BadRequest, "Invalid page"
    end

    page = value.to_i

    unless page.between?(1, 10_000)
      raise ActionController::BadRequest, "Invalid page"
    end

    page
  end

  def require_mutation_method!
    return if request.post?

    raise ActionController::BadRequest,
          "A POST request is required"
  end

  def prevent_sensitive_response_caching
    response.headers["Cache-Control"] = "no-store, private"
  end

  def render_not_found
    render json: {
      error: "The requested directory record was not found."
    }, status: :not_found
  end

  def render_invalid_request
    render json: {
      error: "The directory request is invalid or unavailable."
    }, status: :bad_request
  end

  def render_forbidden
    render json: {
      error: "Directory access is not authorised."
    }, status: :forbidden
  end

  def render_execution_conflict
    render json: {
      error: "The requested discovery conflicts with the execution state."
    }, status: :conflict
  end

  def render_submission_uncertainty(error)
    respond_to do |format|
      format.html do
        redirect_to(
          "/enterprise_directory_users/discovery_history",
          alert: "Execution #{error.run_id} was registered, but job submission is unconfirmed. Review execution history before retrying.",
          status: :see_other
        )
      end

      format.json do
        render json: {
          error: "Discovery registration succeeded but submission is unconfirmed.",
          execution_id: error.run_id
        }, status: :service_unavailable
      end
    end
  end

  def render_execution_failure(error)
    Rails.logger.error(
      "Enterprise user discovery control failed: #{error.class.name}"
    )

    render json: {
      error: "The discovery operation could not be completed."
    }, status: :service_unavailable
  end
end
