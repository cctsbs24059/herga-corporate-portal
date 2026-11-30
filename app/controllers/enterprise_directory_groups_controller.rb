# frozen_string_literal: true

class EnterpriseDirectoryGroupsController < ApplicationController
  protect_from_forgery with: :exception

  before_action :require_portal_administrator
  before_action -> { require_portal_permission(:directory_read) }
  before_action :prevent_sensitive_response_caching

  # Stage 5g WP4B - Discovery mutation authorisation
  before_action -> {
    require_portal_permission(:directory_discover)
  }, only: %i[start_discovery cancel_discovery]

  rescue_from ActiveDirectory::DiscoveryRunStarter::StarterError,
              ActiveDirectory::DiscoveryRunCancellation::CancellationError,
              with: :render_execution_failure

  rescue_from ActiveDirectory::DiscoveryRunStarter::ActiveRunError,
              ActiveDirectory::DiscoveryRunCancellation::StateError,
              with: :render_execution_conflict

  rescue_from DirectoryGroups::DiscoveryControl::ConfigurationError,
              ActiveDirectory::DiscoveryRunStarter::DiscoveryDisabledError,
              with: :render_discovery_invalid

  rescue_from DirectoryGroups::DiscoveryControl::ActorError,
              with: :render_discovery_forbidden

  rescue_from DirectoryGroups::DiscoveryControl::SubmissionError,
              with: :render_submission_uncertainty

  rescue_from ActiveRecord::RecordNotFound do
    render plain: "Directory record not found.", status: :not_found
  end

  rescue_from ActionController::BadRequest do
    render plain: "Invalid directory request.", status: :bad_request
  end

  PER_PAGE = 25

  GROUP_SCOPES = [
    "Global", "Universal", "Domain Local",
    "Builtin Local", "Unknown"
  ].freeze

  GROUP_CATEGORIES = %w[Security Distribution Unknown].freeze
  GROUP_STATUSES = %w[Active Missing Retired].freeze
  MEMBERSHIP_TYPES = %w[Direct Primary].freeze
  RESOLUTION_STATUSES = %w[Resolved Unresolved Ambiguous].freeze

  def index
    @heading = "Enterprise Directory Groups"
    @domains = DirectoryDomain.order(:dns_name)

    @query = scalar(:q, 200)
    @domain_id = optional_id(:domain_id)
    @group_scope = enum_filter(:group_scope, GROUP_SCOPES)
    @group_category = enum_filter(:group_category, GROUP_CATEGORIES)
    @status = enum_filter(:status, GROUP_STATUSES)

    relation = DirectoryGroup.all

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      relation = relation.where(
        "sam_account_name ILIKE :q OR display_name ILIKE :q OR distinguished_name ILIKE :q",
        q: pattern
      )
    end

    relation = relation.where(directory_domain_id: @domain_id) if @domain_id
    relation = relation.where(group_scope: @group_scope) if @group_scope
    relation = relation.where(group_category: @group_category) if @group_category
    relation = relation.where(status: @status) if @status

    @statistics = {
      total: relation.count,
      security: relation.where(group_category: "Security").count,
      distribution: relation.where(group_category: "Distribution").count,
      active: relation.where(status: "Active").count
    }

    @groups = relation.includes(:directory_domain)
                      .order(:sam_account_name, :id)
                      .paginate(page: bounded_page(:page), per_page: PER_PAGE)
  end

  def show
    @heading = "Enterprise Directory Group Profile"

    @group = DirectoryGroup.includes(:directory_domain).find(params[:id])

    @membership_type = enum_filter(:membership_type, MEMBERSHIP_TYPES)
    @resolution_status = enum_filter(:resolution_status, RESOLUTION_STATUSES)

    relation = @group.directory_group_memberships.active

    @membership_statistics = {
      total: relation.count,
      direct: relation.where(membership_type: "Direct").count,
      primary: relation.where(membership_type: "Primary").count,
      resolved: relation.where(resolution_status: "Resolved").count,
      unresolved: relation.where(resolution_status: "Unresolved").count,
      ambiguous: relation.where(resolution_status: "Ambiguous").count,
      nested: relation.where(member_type: "Group").count,
      cross_domain: relation.where.not(
        member_directory_domain_id: @group.directory_domain_id
      ).count
    }

    relation = relation.where(membership_type: @membership_type) if @membership_type
    relation = relation.where(resolution_status: @resolution_status) if @resolution_status

    @memberships = relation.includes(
      :member_directory_user,
      :member_directory_group,
      :member_directory_domain
    ).order(:membership_type, :member_distinguished_name, :id)
     .paginate(page: bounded_page(:page), per_page: 50)

    @parent_memberships = DirectoryGroupMembership.active.resolved
      .where(member_directory_group_id: @group.id)
      .includes(directory_group: :directory_domain)
      .order(:id)
      .paginate(page: bounded_page(:parent_page), per_page: 25)
  end

  # Stage 5g WP4B - Discovery and nested membership actions

  def discovery_history
    @heading = "Enterprise Group Discovery History"

    @available_domains = discovery_control.available_domains
    @history_domains = DirectoryDomain.order(:dns_name)
    @selected_domain_id = optional_id(:domain_id)

    @discovery_runs = discovery_control.history(
      domain_id: params[:domain_id]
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
    @heading = "Group Discovery Execution"

    @discovery_run = discovery_control.find_run(
      run_id: params[:id]
    )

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
    require_post!

    run = discovery_control.start(
      domain_id: params[:directory_domain_id]
    )

    redirect_to(
      enterprise_directory_group_discovery_status_path(run),
      notice: "Group discovery execution #{run.id} was submitted.",
      status: :see_other
    )
  end

  def cancel_discovery
    require_post!

    run = discovery_control.cancel(
      run_id: params[:id]
    )

    redirect_to(
      enterprise_directory_group_discovery_status_path(run),
      notice: "Group discovery execution #{run.id} was cancelled.",
      status: :see_other
    )
  end

  def nested_memberships
    @heading = "Transitive Group Memberships"

    @group = DirectoryGroup.active
                           .includes(:directory_domain)
                           .find(params[:id])

    @resolution = ActiveDirectory::NestedGroupResolution.new(
      group: @group
    ).call

    @nested_groups = DirectoryGroup.where(
      id: @resolution.group_ids
    ).includes(:directory_domain)
     .order(:sam_account_name, :id)
     .paginate(
       page: bounded_page(:group_page),
       per_page: 25
     )

    @nested_users = DirectoryUser.where(
      id: @resolution.user_ids
    ).includes(:directory_domain)
     .order(:sam_account_name, :id)
     .paginate(
       page: bounded_page(:user_page),
       per_page: 50
     )
  end

  private

  def discovery_control
    @discovery_control ||= DirectoryGroups::DiscoveryControl.new(
      actor: current_user
    )
  end

  def require_post!
    raise ActionController::BadRequest unless request.post?
  end

  def render_execution_failure(error)
    Rails.logger.error(
      "Enterprise group discovery failed: #{error.class.name}"
    )

    render plain: "Discovery operation could not be completed.",
           status: :service_unavailable
  end

  def render_execution_conflict
    render plain: "Discovery conflicts with the execution state.",
           status: :conflict
  end

  def render_discovery_invalid
    render plain: "Invalid or unavailable discovery request.",
           status: :bad_request
  end

  def render_discovery_forbidden
    render plain: "Discovery operation is not authorised.",
           status: :forbidden
  end

  def render_submission_uncertainty(error)
    redirect_to(
      enterprise_directory_group_discovery_status_path(error.run_id),
      alert: "Execution registered, but submission is unconfirmed. Review its status before retrying.",
      status: :see_other
    )
  end


  def scalar(key, limit)
    value = params[key]
    return nil if value.nil? || value == ""

    unless value.is_a?(String) &&
           value.valid_encoding? &&
           value.bytesize <= limit &&
           !value.match?(/[[:cntrl:]]/)
      raise ActionController::BadRequest
    end

    value
  end

  def enum_filter(key, allowed)
    value = scalar(key, 100)
    return nil if value.nil?

    raise ActionController::BadRequest unless allowed.include?(value)

    value
  end

  def optional_id(key)
    value = scalar(key, 18)
    return nil unless value

    raise ActionController::BadRequest unless value.match?(/\A[1-9][0-9]*\z/)

    value.to_i
  end

  def bounded_page(key)
    value = optional_id(key) || 1

    raise ActionController::BadRequest unless value.between?(1, 10_000)

    value
  end

  def prevent_sensitive_response_caching
    response.headers["Cache-Control"] = "no-store, private"
  end
end
