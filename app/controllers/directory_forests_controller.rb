# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5c.3 - Enterprise Directory Forest Management
#
# Responsibilities:
# - Display registered Active Directory forests.
# - Provide forest-level inventory statistics.
# - Display registered domain hierarchies.
# - Enforce central directory read permissions.
#
# This controller does not:
# - Perform live LDAP discovery.
# - Modify Active Directory.
# - Delete directory objects.
# - Expose discovery execution diagnostics.
# ============================================================

class DirectoryForestsController < ApplicationController
  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action -> { require_portal_permission(:directory_manage) }, only: %i[new create edit update]
  before_action :set_forest, only: %i[show edit update]

  PER_PAGE = 25

  # ==========================================================
  # FOREST INVENTORY
  # GET /directory_forests
  # ==========================================================

  def index
    @heading = "Enterprise Directory Forests"
    @page_title = "Enterprise Directory Forests"

    # Enterprise directory inventory statistics.

    @forest_count = DirectoryForest.count

    @active_forest_count =
      DirectoryForest.active_forests.count

    @domain_count = DirectoryDomain.count

    @domain_controller_count =
      DirectoryDomainController.count

    @site_count = DirectorySite.count

    @subnet_count = DirectorySubnet.count

    @trust_count = DirectoryTrust.count

    @discovery_enabled_count =
      DirectoryForest.where(discovery_enabled: true).count

    # Search and status filters.

    @query = params[:q].to_s.strip.first(100)

    @status = params[:status].to_s

    unless DirectoryForest::STATUSES.include?(@status)
      @status = ""
    end

    forests = DirectoryForest.all

    if @query.present?
      search_term =
        "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"

      forests = forests.where(
        "directory_forests.name ILIKE :query OR " \
        "directory_forests.root_domain ILIKE :query OR " \
        "directory_forests.display_name ILIKE :query",
        query: search_term
      )
    end

    if @status.present?
      forests = forests.where(status: @status)
    end

    # Pagination.

    @filtered_forest_count = forests.count

    @total_pages = [
      (@filtered_forest_count.to_f / PER_PAGE).ceil,
      1
    ].max

    @current_page = params[:page].to_s.to_i

    @current_page = 1 if @current_page < 1

    if @current_page > @total_pages
      @current_page = @total_pages
    end

    offset = (@current_page - 1) * PER_PAGE

    @forests = forests
               .ordered
               .limit(PER_PAGE)
               .offset(offset)

    # Permission indicators for future management functions.

    @can_manage_directory =
      portal_can?(:directory_manage)

    @can_discover_directory =
      portal_can?(:directory_discover)

    @can_view_directory_audit =
      portal_can?(:directory_audit_read)
  end

  # ==========================================================
  # FOREST DETAILS
  # GET /directory_forests/:id
  # ==========================================================

  def show
    @heading = @forest.display_label

    @page_title = "Enterprise Directory Forest Details"

    # Forest-specific inventory.

    @domain_count =
      @forest.directory_domains.count

    @active_domain_count =
      @forest.directory_domains.active_domains.count

    @child_domain_count =
      @forest.directory_domains.child_domain_records.count

    @domain_controller_count =
      @forest.directory_domain_controllers.count

    @global_catalog_count =
      @forest.directory_domain_controllers
             .where(global_catalog: true)
             .count

    @site_count =
      @forest.directory_sites.count

    @subnet_count =
      @forest.directory_subnets.count

    @trust_count =
      DirectoryTrust.where(
        source_domain_id: @forest.directory_domains.select(:id)
      ).count

    @infrastructure_asset_count =
      InfrastructureAsset.for_forest(@forest).count

    @discovery_enabled_domain_count =
      @forest.directory_domains
             .where(discovery_enabled: true)
             .count

    # Domain hierarchy.
    #
    # Load registered domains once and organise them by
    # parent domain for the future hierarchy view.

    @domains = @forest.directory_domains
                      .includes(:parent_domain)
                      .ordered
                      .to_a

    @root_domain = @domains.find(&:root_domain?)

    @top_level_domains = @domains.select do |domain|
      domain.parent_domain_id.nil?
    end

    @domains_by_parent = @domains.group_by(
      &:parent_domain_id
    )

    # Place the forest root before additional tree roots.

    @top_level_domains.sort_by! do |domain|
      [
        domain.root_domain? ? 0 : 1,
        domain.dns_name
      ]
    end

    # Permission indicators.

    @can_manage_directory =
      portal_can?(:directory_manage)

    @can_discover_directory =
      portal_can?(:directory_discover)

    @can_view_directory_audit =
      portal_can?(:directory_audit_read)
    if portal_can?(:directory_audit_read)
      @configuration_audits = DirectoryConfigurationAudit.where(directory_forest_id: @forest.id)
        .includes(:directory_domain).order(created_at: :desc, id: :desc).limit(50).to_a
      @configuration_audit_actors = User.where(id: @configuration_audits.map(&:actor_id)).pluck(:id, :username).to_h
    end
  end

  def new
    @forest = DirectoryForest.new
  end

  def create
    @forest = DirectoryForest.new
    persist_configuration(:new)
  end

  def edit
  end

  def update
    persist_configuration(:edit)
  end

  private

  def persist_configuration(template)
    DirectoryForest.transaction do
      @forest.lock! if @forest.persisted?
      attributes = params.require(:directory_forest).permit(
        :name, :root_domain, :display_name, :functional_level, :status, :discovery_enabled
      )
      # Directory identity is immutable after registration.
      attributes = attributes.except(:name, :root_domain) if @forest.persisted?
      @forest.assign_attributes(attributes)
      @forest.discovery_enabled = false unless @forest.active?
      if @forest.save
        changes = @forest.saved_changes.except("updated_at", "created_at")
        DirectoryConfigurationAudit.create!(
          directory_forest: @forest, actor_id: current_user.id,
          action_name: template == :new ? "create" : "update", changeset: changes
        ) unless changes.empty?
      end
    end
    if @forest.errors.any?
      render template, status: :unprocessable_entity
    else
      redirect_to directory_forest_path(@forest), notice: "Forest configuration saved.", status: :see_other
    end
  rescue ActiveRecord::RecordNotUnique
    @forest.errors.add(:base, "A forest with this identity already exists.")
    render template, status: :unprocessable_entity
  end

  # ==========================================================
  # FOREST RECORD RESOLUTION
  # ==========================================================

  def set_forest
    @forest = DirectoryForest.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to(
      directory_forests_path,
      alert: "The requested directory forest was not found."
    )
  end
end
