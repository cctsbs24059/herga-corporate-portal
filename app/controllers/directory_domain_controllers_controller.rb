
# frozen_string_literal: true

class DirectoryDomainControllersController < ApplicationController
  PER_PAGE = 25
  MAX_SEARCH_LENGTH = 200

  CONTROLLER_TYPES = [
    "Writable",
    "Read-only",
    "Unknown"
  ].freeze

  GLOBAL_CATALOG_TYPES = [
    "Enabled",
    "Disabled",
    "Unknown"
  ].freeze

  INFRASTRUCTURE_LINK_TYPES = [
    "Linked",
    "Unlinked"
  ].freeze

  FSMO_FILTERS = {
    "pdc_emulator" => :pdc_emulator,
    "rid_master" => :rid_master,
    "infrastructure_master" => :infrastructure_master,
    "schema_master" => :schema_master,
    "domain_naming_master" => :domain_naming_master
  }.freeze

  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action :set_domain_controller, only: [ :show ]

  before_action :load_directory_permissions

  # ==========================================================
  # DOMAIN CONTROLLER INVENTORY
  # ==========================================================

  def index
    @heading = "Domain Controller Inventory"

    load_filters
    load_filter_options
    load_inventory_statistics

    controllers = filtered_domain_controllers

    @filtered_controller_count = controllers.count

    @domain_controllers = controllers
      .includes(
        :directory_site,
        :infrastructure_asset,
        directory_domain: :directory_forest
      )
      .ordered
      .paginate(
        page: @page,
        per_page: PER_PAGE
      )
  end

  # ==========================================================
  # DOMAIN CONTROLLER PROFILE
  # ==========================================================

  def show
    @heading = @domain_controller.hostname

    @domain = @domain_controller.directory_domain

    @forest = @domain.directory_forest

    @site = @domain_controller.directory_site

    @infrastructure_asset =
      @domain_controller.infrastructure_asset

    @fsmo_roles = @domain_controller.fsmo_roles

    @domain_controller_count =
      @domain.directory_domain_controllers.count

    @domain_global_catalog_count =
      @domain.directory_domain_controllers
             .global_catalogs.count

    @domain_writable_controller_count =
      @domain.directory_domain_controllers
             .writable_controllers.count

    @domain_read_only_controller_count =
      @domain.directory_domain_controllers
             .read_only_controllers.count
  end

  private

  # ==========================================================
  # RECORD RESOLUTION
  # ==========================================================

  def set_domain_controller
    @domain_controller =
      DirectoryDomainController
        .includes(
          :directory_site,
          :infrastructure_asset,
          directory_domain: :directory_forest
        )
        .find(params[:id])
  end

  # ==========================================================
  # FILTER PARAMETERS
  # ==========================================================

  def load_filters
    @q = scalar_parameter(:q)
           .strip
           .first(MAX_SEARCH_LENGTH)

    @forest_id =
      positive_identifier(:forest_id)

    @domain_id =
      positive_identifier(:domain_id)

    @site_id =
      if scalar_parameter(:site_id) == "unassigned"
        "unassigned"
      else
        positive_identifier(:site_id)
      end

    @status = allowed_parameter(
      :status,
      DirectoryDomainController::STATUSES
    )

    @discovery_status = allowed_parameter(
      :discovery_status,
      DirectoryDomainController::DISCOVERY_STATUSES
    )

    @controller_type = allowed_parameter(
      :controller_type,
      CONTROLLER_TYPES
    )

    @global_catalog = allowed_parameter(
      :global_catalog,
      GLOBAL_CATALOG_TYPES
    )

    @infrastructure_link = allowed_parameter(
      :infrastructure_link,
      INFRASTRUCTURE_LINK_TYPES
    )

    @fsmo_role = allowed_parameter(
      :fsmo_role,
      FSMO_FILTERS.keys
    )

    @page = positive_identifier(:page) || 1

    @page = [ @page, 100_000 ].min
  end

  def scalar_parameter(name)
    value = params[name]

    value.is_a?(String) ? value : ""
  end

  def positive_identifier(name)
    value = scalar_parameter(name)

    return nil unless value.match?(/\A[1-9][0-9]{0,18}\z/)

    identifier = value.to_i

    return nil if identifier > 9_223_372_036_854_775_807

    identifier
  end

  def allowed_parameter(name, allowed_values)
    value = scalar_parameter(name)

    allowed_values.include?(value) ? value : nil
  end

  # ==========================================================
  # FILTER OPTIONS
  # ==========================================================

  def load_filter_options
    @forests = DirectoryForest.order(:name, :id)

    @domains = DirectoryDomain.order(:dns_name, :id)

    @sites = DirectorySite.order(:name, :id)

    if @forest_id.present?
      @domains = @domains.where(
        directory_forest_id: @forest_id
      )

      @sites = @sites.where(
        directory_forest_id: @forest_id
      )
    end

    @statuses =
      DirectoryDomainController::STATUSES

    @discovery_statuses =
      DirectoryDomainController::DISCOVERY_STATUSES

    @controller_types = CONTROLLER_TYPES

    @global_catalog_types = GLOBAL_CATALOG_TYPES

    @infrastructure_link_types =
      INFRASTRUCTURE_LINK_TYPES

    @fsmo_roles =
      DirectoryDomainController::FSMO_ROLES
  end

  # ==========================================================
  # INVENTORY STATISTICS
  # ==========================================================

  def load_inventory_statistics
    inventory = DirectoryDomainController.all

    @total_controller_count = inventory.count

    @active_controller_count =
      inventory.active_controllers.count

    @maintenance_controller_count =
      inventory.where(status: "Maintenance").count

    @inactive_controller_count =
      inventory.where(status: "Inactive").count

    @retired_controller_count =
      inventory.where(status: "Retired").count

    @global_catalog_count =
      inventory.global_catalogs.count

    @unknown_global_catalog_count =
      inventory.where(global_catalog: nil).count

    @writable_controller_count =
      inventory.writable_controllers.count

    @read_only_controller_count =
      inventory.read_only_controllers.count

    @unknown_controller_type_count =
      inventory.where(read_only: nil).count

    @linked_controller_count =
      inventory.linked_assets.count

    @unlinked_controller_count =
      inventory.unlinked_assets.count

    @unassigned_site_count =
      inventory.where(directory_site_id: nil).count

    @fsmo_controller_count =
      inventory.where(
        "pdc_emulator = TRUE OR " \
        "rid_master = TRUE OR " \
        "infrastructure_master = TRUE OR " \
        "schema_master = TRUE OR " \
        "domain_naming_master = TRUE"
      ).count
  end

  # ==========================================================
  # INVENTORY FILTERING
  # ==========================================================

  def filtered_domain_controllers
    controllers = DirectoryDomainController.all

    controllers = apply_search(controllers)

    controllers = apply_directory_filters(controllers)

    controllers = apply_status_filters(controllers)

    controllers = apply_controller_type_filter(controllers)

    controllers = apply_global_catalog_filter(controllers)

    controllers = apply_infrastructure_filter(controllers)

    controllers = apply_fsmo_filter(controllers)

    controllers
  end

  # ==========================================================
  # SEARCH
  # ==========================================================

  def apply_search(controllers)
    return controllers if @q.blank?

    escaped_search =
      ActiveRecord::Base.sanitize_sql_like(@q)

    search_pattern = "%#{escaped_search}%"

    controllers.where(
      "directory_domain_controllers.hostname ILIKE :search OR " \
      "directory_domain_controllers.fqdn ILIKE :search OR " \
      "directory_domain_controllers.ipv4_address ILIKE :search OR " \
      "directory_domain_controllers.ipv6_address ILIKE :search OR " \
      "directory_domain_controllers.operating_system ILIKE :search OR " \
      "directory_domain_controllers.operating_system_version ILIKE :search",
      search: search_pattern
    )
  end

  # ==========================================================
  # DIRECTORY TOPOLOGY FILTERS
  # ==========================================================

  def apply_directory_filters(controllers)
    if @forest_id.present?
      controllers = controllers.joins(:directory_domain)
        .where(
          directory_domains: {
            directory_forest_id: @forest_id
          }
        )
    end

    if @domain_id.present?
      controllers = controllers.where(
        directory_domain_id: @domain_id
      )
    end

    if @site_id == "unassigned"
      controllers = controllers.where(
        directory_site_id: nil
      )
    elsif @site_id.present?
      controllers = controllers.where(
        directory_site_id: @site_id
      )
    end

    controllers
  end

  # ==========================================================
  # STATUS FILTERS
  # ==========================================================

  def apply_status_filters(controllers)
    if @status.present?
      controllers = controllers.where(
        status: @status
      )
    end

    if @discovery_status.present?
      controllers = controllers.where(
        discovery_status: @discovery_status
      )
    end

    controllers
  end

  # ==========================================================
  # CONTROLLER CLASSIFICATION
  # ==========================================================

  def apply_controller_type_filter(controllers)
    case @controller_type
    when "Writable"
      controllers.writable_controllers

    when "Read-only"
      controllers.read_only_controllers

    when "Unknown"
      controllers.where(read_only: nil)

    else
      controllers
    end
  end

  # ==========================================================
  # GLOBAL CATALOG FILTER
  # ==========================================================

  def apply_global_catalog_filter(controllers)
    case @global_catalog
    when "Enabled"
      controllers.global_catalogs

    when "Disabled"
      controllers.where(global_catalog: false)

    when "Unknown"
      controllers.where(global_catalog: nil)

    else
      controllers
    end
  end

  # ==========================================================
  # INFRASTRUCTURE ASSOCIATION FILTER
  # ==========================================================

  def apply_infrastructure_filter(controllers)
    case @infrastructure_link
    when "Linked"
      controllers.linked_assets

    when "Unlinked"
      controllers.unlinked_assets

    else
      controllers
    end
  end

  # ==========================================================
  # FSMO ROLE FILTER
  # ==========================================================

  def apply_fsmo_filter(controllers)
    attribute = FSMO_FILTERS[@fsmo_role]

    return controllers unless attribute

    controllers.where(attribute => true)
  end

  # ==========================================================
  # CENTRALISED PERMISSIONS
  # ==========================================================

  def load_directory_permissions
    @can_manage_directory =
      portal_can?(:directory_manage)

    @can_discover_directory =
      portal_can?(:directory_discover)

    @can_view_directory_audit =
      portal_can?(:directory_audit_read)

    @can_read_infrastructure =
      portal_can?(:infrastructure_read)
  end
end
