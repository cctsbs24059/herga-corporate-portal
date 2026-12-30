# frozen_string_literal: true

class InfrastructureDiscoveryRunsController < ApplicationController
  PER_PAGE = 25

  before_action -> {
    require_portal_permission(:infrastructure_read)
  }

  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action -> {
    require_portal_permission(:infrastructure_manage)
  }, only: %i[create cancel]

  before_action -> {
    require_portal_permission(:directory_discover)
  }, only: %i[create cancel]

  before_action :set_run, only: %i[show cancel]

  def index
    @domains = DirectoryDomain.order(:dns_name)

    @domain_id = params[:directory_domain_id].to_s
    @status = params[:status].to_s

    runs = discovery_scope

    if @domain_id.match?(/\A[1-9][0-9]{0,18}\z/) &&
       @domain_id.to_i <= 9_223_372_036_854_775_807

      runs = runs.where(directory_domain_id: @domain_id.to_i)
    end

    if %w[Pending Running Successful Partial Failed Cancelled].include?(@status)
      runs = runs.where(status: @status)
    end

    @statistics = discovery_scope.group(:status).count

    @runs = runs.includes(:directory_domain)
                .order(created_at: :desc, id: :desc)
                .paginate(
                  page: bounded_page(:page),
                  per_page: PER_PAGE
                )
  end

  def show
    @events = DirectoryDiscoveryEvent
      .where(directory_discovery_run_id: @run.id)
      .order(occurred_at: :desc, id: :desc)
      .paginate(page: bounded_page(:event_page), per_page: 50)

    @associated_assets = InfrastructureAsset
      .where(directory_discovery_run_id: @run.id)

    @associated_asset_count = @associated_assets.count

    @associated_assets = @associated_assets
      .order(:hostname, :id)
      .paginate(page: bounded_page(:asset_page), per_page: 25)
  end

  def create
    domain = DirectoryDomain.find(
      required_identifier(:directory_domain_id)
    )

    unless domain.discovery_ready?
      redirect_to infrastructure_discovery_runs_path,
                  alert: "Discovery is not enabled for this domain.",
                  status: :see_other
      return
    end

    run = ActiveDirectory::DiscoveryRunStarter.new(
      domain: domain,
      initiated_by: current_user,
      trigger_type: "Manual",
      discovery_type: "Infrastructure"
    ).call

    submit_run(run)

  rescue ActiveDirectory::DiscoveryRunStarter::StarterError => error
    Rails.logger.warn(
      "Infrastructure discovery registration failed: #{error.class.name}"
    )

    redirect_to infrastructure_discovery_runs_path,
                alert: "Discovery could not be registered. Check for an active execution or disabled discovery.",
                status: :see_other
  end

  def cancel
    ActiveDirectory::DiscoveryRunCancellation.new(
      run_id: @run.id,
      execution_token: @run.execution_token,
      actor: current_user
    ).call

    redirect_to infrastructure_discovery_run_path(@run),
                notice: "Infrastructure discovery cancelled.",
                status: :see_other

  rescue ActiveDirectory::DiscoveryRunCancellation::CancellationError => error
    Rails.logger.warn(
      "Infrastructure cancellation failed: #{error.class.name}"
    )

    redirect_to infrastructure_discovery_run_path(@run),
                alert: "Cancellation could not be completed. Review the current execution status.",
                status: :see_other
  end

  private

  def discovery_scope
    DirectoryDiscoveryRun.where(discovery_type: "Infrastructure")
  end

  def set_run
    @run = discovery_scope.find(required_identifier(:id))
  end

  def submit_run(run)
    ActiveDirectory::DiscoveryJobSubmission.new(
      run_id: run.id,
      execution_token: run.execution_token
    ).call

    redirect_to infrastructure_discovery_run_path(run),
                notice: "Infrastructure discovery submitted for background execution.",
                status: :see_other

  rescue StandardError => error
    Rails.logger.error(
      "Infrastructure discovery submission outcome: #{error.class.name}"
    )

    redirect_to infrastructure_discovery_run_path(run),
                alert: "Submission could not be confirmed. Review the registered execution before retrying.",
                status: :see_other
  end

  def required_identifier(name)
    value = params[name]

    unless value.is_a?(String) &&
           value.match?(/\A[1-9][0-9]{0,18}\z/) &&
           value.to_i <= 9_223_372_036_854_775_807

      raise ActiveRecord::RecordNotFound
    end

    value.to_i
  end

  def bounded_page(name)
    value = params[name].to_s

    return 1 unless value.match?(/\A[0-9]{1,6}\z/)

    [ [ value.to_i, 1 ].max, 10_000 ].min
  end
end
