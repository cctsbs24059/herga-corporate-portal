# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Enterprise Directory Domain Management
# Stage 5c.5
# ============================================================

class DirectoryDomainsController < ApplicationController
  before_action -> { require_portal_permission(:directory_read) }
  before_action -> { require_portal_permission(:directory_manage) }, only: %i[new create edit update]
  before_action :set_domain, only: %i[show edit update]

  PER_PAGE = 25

  # ----------------------------------------------------------
  # Enterprise directory domain inventory
  # ----------------------------------------------------------

  def index
    @heading = "Enterprise Directory Domains"
    @page_title = "Enterprise Directory Domains"

    load_inventory_statistics
    load_filter_options
    load_filter_parameters

    domains = DirectoryDomain.includes(
      :directory_forest,
      :parent_domain
    )

    domains = apply_search(domains)
    domains = apply_filters(domains)

    @filtered_domain_count = domains.count

    @total_pages = [
      (@filtered_domain_count.to_f / PER_PAGE).ceil,
      1
    ].max

    @current_page = [
      params[:page].to_s.to_i,
      1
    ].max

    @current_page = [
      @current_page,
      @total_pages
    ].min

    offset = (@current_page - 1) * PER_PAGE

    @domains = domains.ordered
                      .limit(PER_PAGE)
                      .offset(offset)

    load_directory_permissions
  end

  # ----------------------------------------------------------
  # Individual domain profile
  # ----------------------------------------------------------

  def show
    @heading = @domain.display_label
    @page_title = "Enterprise Directory Domain Details"

    @forest = @domain.directory_forest

    # Stage 5d.8d - Manual discovery controls
    @can_read_discovery_controls = portal_can?(:directory_read)

    @active_directory_discovery_run = nil

    if @can_read_discovery_controls == true
      @active_directory_discovery_run =
        DirectoryDiscoveryRun.active_runs
          .where(directory_forest_id: @forest.id)
          .includes(:directory_domain)
          .order(created_at: :desc, id: :desc)
          .first
    end
    @hierarchy_domains = @forest.directory_domains.ordered.to_a
    @parent_domain = @domain.parent_domain

    @child_domains = @domain.child_domains.ordered

    @child_domain_count = @child_domains.count

    @active_child_domain_count =
      @child_domains.active_domains.count

    @ancestor_domains = @domain.ancestor_domains

    @hierarchy_depth = @domain.hierarchy_depth

    @hierarchy_path = @domain.hierarchy_path

    controllers = DirectoryDomainController.where(
      directory_domain_id: @domain.id
    )

    @domain_controller_count = controllers.count

    @active_domain_controller_count =
      controllers.active_controllers.count

    @global_catalog_count =
      controllers.where(global_catalog: true).count

    @read_only_domain_controller_count =
      controllers.where(read_only: true).count

    @writable_domain_controller_count =
      controllers.where(read_only: false).count

    @domain_controllers = controllers.ordered

    assets = InfrastructureAsset.where(
      directory_domain_id: @domain.id
    )

    @infrastructure_asset_count = assets.count

    @active_infrastructure_asset_count =
      assets.active_assets.count

    @directory_managed_asset_count =
      assets.directory_assets.count

    @manually_registered_asset_count =
      assets.manual_assets.count

    @infrastructure_assets =
      assets.ordered.limit(25)

    outgoing_trusts = DirectoryTrust.where(
      source_domain_id: @domain.id
    )

    incoming_trusts = DirectoryTrust.where(
      target_domain_id: @domain.id
    )

    @outgoing_trust_count = outgoing_trusts.count

    @incoming_trust_count = incoming_trusts.count

    @trust_count =
      outgoing_trusts.or(incoming_trusts).count

    @outgoing_trusts = outgoing_trusts.ordered

    @incoming_trusts = incoming_trusts.ordered

    @site_count = controllers
                  .where.not(directory_site_id: nil)
                  .distinct
                  .count(:directory_site_id)

    @discovery_run_count =
      DirectoryDiscoveryRun.where(
        directory_domain_id: @domain.id
      ).count

    load_directory_permissions
    if portal_can?(:directory_audit_read)
      @configuration_audits = DirectoryConfigurationAudit.where(directory_domain_id: @domain.id)
        .includes(:directory_domain).order(created_at: :desc, id: :desc).limit(50).to_a
      @configuration_audit_actors = User.where(id: @configuration_audits.map(&:actor_id)).pluck(:id, :username).to_h
    end
  end

  def new
    @domain = DirectoryDomain.new
    load_configuration_options
  end

  def create
    @domain = DirectoryDomain.new
    persist_configuration(:new)
  end

  def edit
    load_configuration_options
  end

  def update
    persist_configuration(:edit)
  end

  private

  def load_configuration_options
    @configuration_forests = DirectoryForest.ordered
    @configuration_parents = DirectoryDomain.ordered.includes(:directory_forest)
  end

  def persist_configuration(template)
    saved = false
    DirectoryDomain.transaction do
      @domain.lock! if @domain.persisted?
      fields = %i[display_name functional_level description notes status discovery_enabled]
      fields += %i[dns_name netbios_name directory_forest_id domain_type parent_domain_id] if @domain.new_record?
      @domain.assign_attributes(params.require(:directory_domain).permit(*fields))
      @domain.discovery_enabled = false unless @domain.status == "Active"
      if @domain.save
        changes = @domain.saved_changes.except("created_at", "updated_at")
        unless changes.empty?
          DirectoryConfigurationAudit.create!(
            directory_forest: @domain.directory_forest,
            directory_domain: @domain,
            actor_id: current_user.id,
            action_name: template == :new ? "create" : "update",
            changeset: changes
          )
        end
        saved = true
      end
    end
    if saved
      redirect_to directory_domain_path(@domain), notice: "Domain configuration saved.", status: :see_other
    else
      load_configuration_options
      render template, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::InvalidForeignKey
    @domain.errors.add(:base, "The directory identity conflicts with an existing record or reference.")
    load_configuration_options
    render template, status: :unprocessable_entity
  end

  # ----------------------------------------------------------
  # Domain record resolution
  # ----------------------------------------------------------

  def set_domain
    @domain = DirectoryDomain.includes(
      :directory_forest,
      :parent_domain
    ).find(params[:id])

  rescue ActiveRecord::RecordNotFound
    redirect_to(
      directory_domains_path,
      alert: "The requested directory domain was not found."
    )
  end

  # ----------------------------------------------------------
  # Enterprise inventory statistics
  # ----------------------------------------------------------

  def load_inventory_statistics
    @forest_count = DirectoryForest.count

    @domain_count = DirectoryDomain.count

    @active_domain_count =
      DirectoryDomain.active_domains.count

    @root_domain_count =
      DirectoryDomain.root_domains.count

    @child_domain_count =
      DirectoryDomain.child_domain_records.count

    @tree_root_domain_count =
      DirectoryDomain.where(
        domain_type: "Tree Root"
      ).count

    @domain_controller_count =
      DirectoryDomainController.count

    @trust_count = DirectoryTrust.count

    @discovery_enabled_count =
      DirectoryDomain.where(
        discovery_enabled: true
      ).count

    @assigned_infrastructure_asset_count =
      InfrastructureAsset.where.not(
        directory_domain_id: nil
      ).count
  end

  # ----------------------------------------------------------
  # Available filtering options
  # ----------------------------------------------------------

  def load_filter_options
    @forests = DirectoryForest.ordered

    @domain_types = [
      "Root",
      "Child",
      "Tree Root"
    ].freeze

    @domain_statuses = DirectoryDomain::STATUSES
  end

  # ----------------------------------------------------------
  # Normalise incoming filter parameters
  # ----------------------------------------------------------

  def load_filter_parameters
    @query = params[:q].to_s.strip.first(100)

    @status = params[:status].to_s

    unless @domain_statuses.include?(@status)
      @status = ""
    end

    @domain_type = params[:domain_type].to_s

    unless @domain_types.include?(@domain_type)
      @domain_type = ""
    end

    requested_forest_id = params[:forest_id].to_s

    @forest_id = ""

    if requested_forest_id.match?(/\A[0-9]{1,18}\z/)
      forest = DirectoryForest.find_by(
        id: requested_forest_id.to_i
      )

      @forest_id = forest.id.to_s if forest
    end
  end

  # ----------------------------------------------------------
  # Parameterised domain search
  # ----------------------------------------------------------

  def apply_search(domains)
    return domains if @query.blank?

    search_term =
      "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

    domains.where(
      "directory_domains.dns_name ILIKE :query OR " \
      "directory_domains.netbios_name ILIKE :query OR " \
      "directory_domains.display_name ILIKE :query",
      query: search_term
    )
  end

  # ----------------------------------------------------------
  # Forest, status and domain type filters
  # ----------------------------------------------------------

  def apply_filters(domains)
    if @forest_id.present?
      domains = domains.where(
        directory_forest_id: @forest_id
      )
    end

    if @status.present?
      domains = domains.where(
        status: @status
      )
    end

    if @domain_type.present?
      domains = domains.where(
        domain_type: @domain_type
      )
    end

    domains
  end

  # ----------------------------------------------------------
  # Central directory permissions
  # ----------------------------------------------------------

  def load_directory_permissions
    @can_manage_directory =
      portal_can?(:directory_manage)

    @can_discover_directory =
      portal_can?(:directory_discover)

    @can_view_directory_audit =
      portal_can?(:directory_audit_read)
  end
end
