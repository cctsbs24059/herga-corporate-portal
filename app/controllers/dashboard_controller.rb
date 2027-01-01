
# Controls the main HERGA Corporate Portal homepage.
#
# Displays registered corporate applications, dashboard
# statistics, announcements and service information.
#
# Existing Active Directory authentication and
# authorisation are inherited from ApplicationController.

class DashboardController < ApplicationController
  # GET /
  # GET /dashboard
  def index
    # Corporate dashboard heading.
    @heading = "HERGA Corporate Portal"

    # --------------------------------------------------
    # EXISTING APPLICATION FUNCTIONALITY
    # --------------------------------------------------

    # Retrieve active applications in display order.
    @portal_applications = PortalApplication
                             .active_apps
                             .ordered

    # Count active applications.
    @application_count = @portal_applications.size

    response.headers["Cache-Control"] = "private, no-store"
    @dashboard_announcements = []
    @announcement_count = 0
    if portal_can?(:portal_read)
      live_announcements = CorporateAnnouncement.visible_to(current_portal_roles)
      @announcement_count = live_announcements.count
      @dashboard_announcements = live_announcements.limit(3).to_a
      @announcement_receipts = CorporateAnnouncement.receipts_for(current_user, @dashboard_announcements)
    end

    # IT service monitoring will be implemented later.
    @service_count = 0

    # --------------------------------------------------
    # DASHBOARD INFORMATION
    # --------------------------------------------------

    @page_title = "Corporate Dashboard"

    @current_time = Time.current

    # Local directory inventory; do not query LDAP from this section.
    @can_read_directory = portal_can?(:directory_read)

    # Stage 5f.9b - Enterprise directory user statistics.
    # Preserve the administrator boundary of the user inventory.
    @can_read_directory_users =
      @can_read_directory && portal_admin?

    if @can_read_directory_users
      # Stage 5g WP4 - Group dashboard statistics
      @enterprise_group_statistics = {
        groups: DirectoryGroup.count,
        security_groups: DirectoryGroup.where(group_category: "Security").count,
        memberships: DirectoryGroupMembership.active.count,
        unresolved: DirectoryGroupMembership.active.where(
          resolution_status: "Unresolved"
        ).count
      }

      directory_statistics =
        DirectoryUsers::DashboardStatistics.new

      @directory_user_statistics =
        directory_statistics.call

      @directory_user_domain_population =
        directory_statistics.domain_population

      @directory_user_security_posture =
        directory_statistics.security_posture

      @directory_user_lifecycle_statistics =
        directory_statistics.lifecycle_statistics

      @directory_user_execution_statistics =
        directory_statistics.discovery_execution_statistics
    end

    if @can_read_directory
      @directory_statistics = {
        "Registered forests" => DirectoryForest.count,
        "Registered domains" => DirectoryDomain.count,
        "Root domains" => DirectoryDomain.where(domain_type: "Root").count,
        "Child domains" => DirectoryDomain.where(domain_type: "Child").count,
        "Tree-root domains" => DirectoryDomain.where(domain_type: "Tree Root").count,
        "Domain controllers" => DirectoryDomainController.count,
        "Directory sites" => DirectorySite.count,
        "Network subnets" => DirectorySubnet.count,
        "Directory trusts" => DirectoryTrust.count
      }
      @directory_enabled_forests = DirectoryForest.where(discovery_enabled: true).count
      @directory_enabled_domains = DirectoryDomain.where(discovery_enabled: true).count
      @directory_discovery_statuses = DirectoryForest.group(:discovery_status).count

      # Stage 5d.9b - Domain controller inventory statistics.
      # Statistics are derived exclusively from local persistence.
      controller_scope = DirectoryDomainController.all

      @directory_controller_statistics = {
        total: @directory_statistics.fetch("Domain controllers"),
        active: controller_scope.where(status: "Active").count,
        writable: controller_scope.where(read_only: false).count,
        read_only: controller_scope.where(read_only: true).count,
        unknown_type: controller_scope.where(read_only: nil).count,
        global_catalog: controller_scope.where(global_catalog: true).count,
        linked: controller_scope.where.not(infrastructure_asset_id: nil).count,
        unlinked: controller_scope.where(infrastructure_asset_id: nil).count
      }

      # Restrict execution statistics to domain controller discovery.
      discovery_scope = DirectoryDiscoveryRun.where(
        discovery_type: "Domain Controllers"
      )

      discovery_counts = discovery_scope.group(:status).count

      @directory_execution_statistics = {
        total: discovery_counts.values.sum,
        active: discovery_counts.fetch("Pending", 0) +
                discovery_counts.fetch("Running", 0),
        pending: discovery_counts.fetch("Pending", 0),
        running: discovery_counts.fetch("Running", 0),
        successful: discovery_counts.fetch("Successful", 0),
        partial: discovery_counts.fetch("Partial", 0),
        failed: discovery_counts.fetch("Failed", 0),
        cancelled: discovery_counts.fetch("Cancelled", 0)
      }

      # Stage 5e.9b - Directory trust inventory statistics.
      # Local inventory only; no live LDAP operations.
      trust_scope = DirectoryTrust.all

      trust_status_counts = trust_scope.group(:status).count
      trust_direction_counts = trust_scope.group(:direction).count
      trust_type_counts = trust_scope.group(:trust_type).count
      trust_scope_counts = trust_scope.group(:trust_scope).count

      selective_authentication_counts =
        trust_scope.group(:selective_authentication).count

      sid_filtering_counts =
        trust_scope.group(:sid_filtering_enabled).count

      @directory_trust_statistics = {
        total: trust_status_counts.values.sum,

        active: trust_status_counts.fetch("Active", 0),
        inactive: trust_status_counts.fetch("Inactive", 0),
        unconfirmed: trust_status_counts.fetch("Unconfirmed", 0),
        retired: trust_status_counts.fetch("Retired", 0),

        bidirectional: trust_direction_counts.fetch("Bidirectional", 0),
        inbound: trust_direction_counts.fetch("Inbound", 0),
        outbound: trust_direction_counts.fetch("Outbound", 0),
        disabled_direction: trust_direction_counts.fetch("Disabled", 0),
        unknown_direction: trust_direction_counts.fetch("Unknown", 0),

        uplevel: trust_type_counts.fetch("Uplevel", 0),
        downlevel: trust_type_counts.fetch("Downlevel", 0),
        mit: trust_type_counts.fetch("MIT", 0),
        dce: trust_type_counts.fetch("DCE", 0),
        unknown_type: trust_type_counts.fetch("Unknown", 0),

        intra_forest: trust_scope_counts.fetch("Intra-Forest", 0),
        forest: trust_scope_counts.fetch("Forest", 0),
        external: trust_scope_counts.fetch("External", 0),
        realm: trust_scope_counts.fetch("Realm", 0),
        unknown_scope: trust_scope_counts.fetch("Unknown", 0),

        registered_targets: trust_scope.where.not(
          target_domain_id: nil
        ).count,

        unregistered_targets: trust_scope.where(
          target_domain_id: nil
        ).count,

        selective_authentication_enabled:
          selective_authentication_counts.fetch(true, 0),

        selective_authentication_disabled:
          selective_authentication_counts.fetch(false, 0),

        selective_authentication_unknown:
          selective_authentication_counts.fetch(nil, 0),

        sid_filtering_enabled:
          sid_filtering_counts.fetch(true, 0),

        sid_filtering_disabled:
          sid_filtering_counts.fetch(false, 0),

        sid_filtering_unknown:
          sid_filtering_counts.fetch(nil, 0),

        unknown_security_attributes: trust_scope.where(
          "intra_forest IS NULL OR transitive IS NULL OR "           "forest_transitive IS NULL OR "           "selective_authentication IS NULL OR "           "sid_filtering_enabled IS NULL"
        ).count
      }

      # Trust execution statistics are isolated from domain
      # controller discovery and other discovery types.
      trust_discovery_scope = DirectoryDiscoveryRun.where(
        discovery_type: "Trusts"
      ).where.not(directory_domain_id: nil)

      trust_discovery_counts =
        trust_discovery_scope.group(:status).count

      @directory_trust_execution_statistics = {
        total: trust_discovery_counts.values.sum,

        active: trust_discovery_counts.fetch("Pending", 0) +
                trust_discovery_counts.fetch("Running", 0),

        pending: trust_discovery_counts.fetch("Pending", 0),
        running: trust_discovery_counts.fetch("Running", 0),
        successful: trust_discovery_counts.fetch("Successful", 0),
        partial: trust_discovery_counts.fetch("Partial", 0),
        failed: trust_discovery_counts.fetch("Failed", 0),
        cancelled: trust_discovery_counts.fetch("Cancelled", 0)
      }
    end

    # --------------------------------------------------
    # INFRASTRUCTURE MODULES
    # --------------------------------------------------

    # These are planned modules.
    # No live Active Directory queries are made here.

    @security_audit_sources = SecurityAudit::Access.sources(admin: portal_admin?) { |p| portal_can?(p) }
    @infrastructure_modules = [
      {
        title: "Active Directory Users",
        description: "Browse domain user accounts and account status.",
        icon: "bi-people",
        status: "Available"
      },
      {
        title: "Security Groups",
        description: "Review Active Directory security groups and memberships.",
        icon: "bi-shield-lock",
        status: "Available"
      },
      {
        title: "Domain Computers",
        description: "Browse domain-joined computers and workstations.",
        icon: "bi-pc-display",
        status: "Available"
      },
      {
        title: "Infrastructure Servers",
        description: "View corporate servers and infrastructure information.",
        icon: "bi-hdd-network",
        status: "Available"
      },
      {
        title: "Security & Audit",
        description: "Review directory changes and notification audit records.",
        icon: "bi-journal-text",
        status: @security_audit_sources.any? ? "Available" : "Restricted"
      }
    ]
  end
end
