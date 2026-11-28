# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.8b - Directory Discovery Run Management
#
# Responsibilities:
# - Present directory discovery execution history.
# - Present individual discovery execution records.
# - Authorise manual discovery requests.
# - Register and submit controlled discovery executions.
# - Authorise controlled discovery cancellation.
#
# LDAP operations are performed by background services.
# Execution tokens are never accepted from request parameters.
# ============================================================

class DirectoryDiscoveryRunsController < ApplicationController

  PER_PAGE = 25
  EVENT_PER_PAGE = 50
  MAX_SEARCH_LENGTH = 200

  TRIGGER_TYPES = [
    "Manual",
    "Scheduled",
    "System"
  ].freeze

  DISCOVERY_TYPE = "Domain Controllers".freeze

  RUN_STATUSES = [
    "Pending",
    "Running",
    "Successful",
    "Partial",
    "Failed",
    "Cancelled"
  ].freeze

  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action -> {
    require_portal_permission(:directory_discover)
  }, only: %i[create cancel]

  before_action :set_discovery_run, only: %i[show cancel]

  before_action :load_directory_permissions

  # ==========================================================
  # DISCOVERY EXECUTION HISTORY
  # ==========================================================

  def index

    @heading = "Directory Discovery History"

    load_filters
    load_filter_options
    load_statistics

    runs = filtered_discovery_runs

    @filtered_run_count = runs.count

    @discovery_runs = runs
      .includes(
        :directory_forest,
        :directory_domain
      )
      .order(created_at: :desc, id: :desc)
      .paginate(
        page: @page,
        per_page: PER_PAGE
      )

    @discovery_actors = User.where(
      id: @discovery_runs.map(&:initiated_by_id).compact.uniq
    ).index_by(&:id)

  end

  # ==========================================================
  # DISCOVERY EXECUTION PROFILE
  # ==========================================================

  def show

    @heading = "Directory Discovery Execution"

    @forest = @discovery_run.directory_forest
    @domain = @discovery_run.directory_domain

    @initiating_user = User.find_by(
      id: @discovery_run.initiated_by_id
    )

    @events = DirectoryDiscoveryEvent
      .where(
        directory_discovery_run_id: @discovery_run.id
      )
      .order(occurred_at: :desc, id: :desc)
      .paginate(
        page: bounded_page(:event_page),
        per_page: EVENT_PER_PAGE
      )

    @event_count = DirectoryDiscoveryEvent
      .where(
        directory_discovery_run_id: @discovery_run.id
      )
      .count

    @can_cancel_discovery =
      @can_discover_directory &&
      (
        @discovery_run.pending? ||
        @discovery_run.running?
      )

  end

  # ==========================================================
  # MANUAL DISCOVERY REQUEST
  # ==========================================================

  def create

    domain = DirectoryDomain.find(
      required_identifier(:directory_domain_id)
    )

    unless domain.discovery_ready?

      redirect_to directory_domain_path(domain),
                  alert: "Discovery is not enabled for this domain.",
                  status: :see_other

      return

    end

    run = ActiveDirectory::DiscoveryRunStarter.new(
      domain: domain,
      initiated_by: current_user,
      trigger_type: "Manual"
    ).call

    submit_discovery_run(run)

  rescue ActiveDirectory::DiscoveryRunStarter::ActiveRunError

    redirect_to directory_domain_path(domain),
                alert: "A discovery execution is already active " \
                       "for this forest.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryRunStarter::DiscoveryDisabledError

    redirect_to directory_domain_path(domain),
                alert: "Forest or domain discovery is disabled.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryRunStarter::StarterError => error

    log_discovery_error("registration", error)

    redirect_to directory_domain_path(domain),
                alert: "Directory discovery could not be registered.",
                status: :see_other

  end

  # ==========================================================
  # CONTROLLED DISCOVERY CANCELLATION
  # ==========================================================

  def cancel

    ActiveDirectory::DiscoveryRunCancellation.new(
      run_id: @discovery_run.id,
      execution_token: @discovery_run.execution_token,
      actor: current_user
    ).call

    redirect_to directory_discovery_run_path(@discovery_run),
                notice: "Directory discovery has been cancelled.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryRunCancellation::StateError

    redirect_to directory_discovery_run_path(@discovery_run),
                alert: "This discovery execution can no longer " \
                       "be cancelled.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryRunCancellation::CancellationError => error

    log_discovery_error("cancellation", error)

    redirect_to directory_discovery_run_path(@discovery_run),
                alert: "Directory discovery cancellation " \
                       "could not be completed.",
                status: :see_other

  end

  private

  # ==========================================================
  # DISCOVERY SCOPE
  # ==========================================================

  def discovery_scope

    DirectoryDiscoveryRun.where(
      discovery_type: DISCOVERY_TYPE
    )

  end

  def set_discovery_run

    @discovery_run = discovery_scope
      .includes(
        :directory_forest,
        :directory_domain
      )
      .find(required_identifier(:id))

  end

  # ==========================================================
  # BACKGROUND JOB SUBMISSION
  # ==========================================================

  def submit_discovery_run(run)

    ActiveDirectory::DiscoveryJobSubmission.new(
      run_id: run.id,
      execution_token: run.execution_token
    ).call

    redirect_to directory_discovery_run_path(run),
                notice: "Domain controller discovery has been " \
                        "submitted for background execution.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryJobSubmission::QueueSubmissionError => error

    log_discovery_error("queue submission", error)

    redirect_to directory_discovery_run_path(run),
                alert: "The discovery run was registered, but queue " \
                       "submission could not be confirmed. Review " \
                       "the execution status before taking further action.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryJobSubmission::SubmissionError => error

    log_discovery_error("submission", error)

    redirect_to directory_discovery_run_path(run),
                alert: "The discovery run was registered, but " \
                       "background submission could not be completed. " \
                       "Review the execution status.",
                status: :see_other

  rescue StandardError => error

    # Registration has already completed. An unexpected error
    # must not result in automatic resubmission.

    log_discovery_error("unexpected submission outcome", error)

    redirect_to directory_discovery_run_path(run),
                alert: "The discovery submission outcome is uncertain. " \
                       "Review the registered execution before retrying.",
                status: :see_other

  end

  # ==========================================================
  # REQUEST PARAMETER VALIDATION
  # ==========================================================

  def scalar_parameter(name)

    value = params[name]

    value.is_a?(String) ? value : ""

  end

  def positive_identifier(name)

    value = scalar_parameter(name)

    return nil unless value.match?(
      /\A[1-9][0-9]{0,18}\z/
    )

    identifier = value.to_i

    return nil if identifier > 9_223_372_036_854_775_807

    identifier

  end

  def required_identifier(name)

    identifier = positive_identifier(name)

    unless identifier

      raise ActiveRecord::RecordNotFound,
            "Directory record unavailable"

    end

    identifier

  end

  def bounded_page(name)

    page = positive_identifier(name) || 1

    [page, 100_000].min

  end

  # ==========================================================
  # DISCOVERY HISTORY FILTERS
  # ==========================================================

  def load_filters

    @q = scalar_parameter(:q).strip.first(MAX_SEARCH_LENGTH)

    trigger = scalar_parameter(:trigger_type)

    @trigger_type = TRIGGER_TYPES.include?(trigger) ? trigger : nil

    @forest_id = positive_identifier(:forest_id)
    @domain_id = positive_identifier(:domain_id)

    status = scalar_parameter(:status)

    @status = RUN_STATUSES.include?(status) ? status : nil

    @page = bounded_page(:page)

  end

  def load_filter_options

    @forests = DirectoryForest.order(:name, :id)

    @domains = DirectoryDomain.order(:dns_name, :id)

    if @forest_id.present?

      @domains = @domains.where(
        directory_forest_id: @forest_id
      )

    end

    @statuses = RUN_STATUSES

    @trigger_types = TRIGGER_TYPES

  end

  def filtered_discovery_runs

    runs = discovery_scope

    if @q.present?

      if @q.match?(/\A[1-9][0-9]{0,18}\z/) &&
         @q.to_i <= 9_223_372_036_854_775_807

        runs = runs.where(id: @q.to_i)

      else

        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%"

        runs = runs
          .left_joins(:directory_forest, :directory_domain)
          .where(
            "directory_forests.name ILIKE :pattern OR " \
            "directory_domains.dns_name ILIKE :pattern",
            pattern: pattern
          )

      end

    end

    if @trigger_type.present?

      runs = runs.where(trigger_type: @trigger_type)

    end

    if @forest_id.present?

      runs = runs.where(
        directory_forest_id: @forest_id
      )

    end

    if @domain_id.present?

      runs = runs.where(
        directory_domain_id: @domain_id
      )

    end

    if @status.present?

      runs = runs.where(status: @status)

    end

    runs

  end

  # ==========================================================
  # DISCOVERY STATISTICS
  # ==========================================================

  def load_statistics

    counts = discovery_scope.group(:status).count

    @total_run_count = counts.values.sum

    @pending_run_count = counts.fetch("Pending", 0)

    @running_run_count = counts.fetch("Running", 0)

    @successful_run_count = counts.fetch("Successful", 0)

    @partial_run_count = counts.fetch("Partial", 0)

    @failed_run_count = counts.fetch("Failed", 0)

    @cancelled_run_count = counts.fetch("Cancelled", 0)

    @active_run_count =
      @pending_run_count + @running_run_count

  end

  # ==========================================================
  # CENTRAL AUTHORISATION
  # ==========================================================

  def load_directory_permissions

    @can_manage_directory = portal_can?(:directory_manage)

    @can_discover_directory = portal_can?(:directory_discover)

    @can_view_directory_audit = portal_can?(:directory_audit_read)

  end

  # ==========================================================
  # SANITISED ERROR LOGGING
  # ==========================================================

  def log_discovery_error(operation, error)

    Rails.logger.warn(
      "[Enterprise Directory] Discovery #{operation} " \
      "unsuccessful: #{error.class.name}"
    )

  end

end