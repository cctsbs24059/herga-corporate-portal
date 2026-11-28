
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

    # Announcements will be implemented in Phase 2.
    @announcement_count = 0

    # IT service monitoring will be implemented later.
    @service_count = 0

    # --------------------------------------------------
    # DASHBOARD INFORMATION
    # --------------------------------------------------

    @page_title = "Corporate Dashboard"

    @current_time = Time.current

    # Local directory inventory; do not query LDAP from this section.
    @can_read_directory = portal_can?(:directory_read)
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
    end

    # --------------------------------------------------
    # INFRASTRUCTURE MODULES
    # --------------------------------------------------

    # These are planned modules.
    # No live Active Directory queries are made here.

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
        description: "Review portal security events and audit records.",
        icon: "bi-journal-text",
        status: "Planned"
      }
    ]

  end

end
