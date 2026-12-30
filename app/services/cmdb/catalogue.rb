module Cmdb
  class Catalogue
    CI_TYPES = [
      [ "physical_server", "Physical Server", "Compute" ],
      [ "windows_server", "Windows Server", "Compute" ],
      [ "linux_server", "Linux Server", "Compute" ],
      [ "windows_workstation", "Windows Workstation", "Compute" ],
      [ "linux_workstation", "Linux Workstation", "Compute" ],
      [ "macos_workstation", "macOS Workstation", "Compute" ],
      [ "unclassified_computer", "Unclassified Computer", "Compute" ],

      [ "hyperv_host", "Hyper-V Host", "Virtualisation" ],
      [ "virtual_machine", "Virtual Machine", "Virtualisation" ],
      [ "virtual_switch", "Virtual Switch", "Virtualisation" ],
      [ "virtual_network_adapter", "Virtual Network Adapter", "Virtualisation" ],
      [ "virtual_disk", "Virtual Disk", "Virtualisation" ],
      [ "failover_cluster", "Failover Cluster", "Virtualisation" ],
      [ "cluster_node", "Cluster Node", "Virtualisation" ],
      [ "cluster_group", "Cluster Group", "Virtualisation" ],
      [ "vmware_host", "VMware Host", "Virtualisation" ],

      [ "network_switch", "Network Switch", "Network" ],
      [ "router", "Router", "Network" ],
      [ "firewall", "Firewall", "Network" ],
      [ "wireless_access_point", "Wireless Access Point", "Network" ],
      [ "load_balancer", "Load Balancer", "Network" ],
      [ "network_subnet", "Network Subnet", "Network" ],
      [ "vlan", "VLAN", "Network" ],

      [ "host_volume", "Host Volume", "Storage" ],
      [ "storage_appliance", "Storage Appliance", "Storage" ],
      [ "nas", "Network Attached Storage", "Storage" ],
      [ "san", "Storage Area Network", "Storage" ],
      [ "smb_share", "SMB Share", "Storage" ],
      [ "dfs_namespace", "DFS Namespace", "Storage" ],
      [ "dfs_folder", "DFS Folder", "Storage" ],
      [ "dfs_folder_target", "DFS Folder Target", "Storage" ],
      [ "dfs_replication", "DFS Replication", "Storage" ],

      [ "directory_forest", "Directory Forest", "Directory Services" ],
      [ "directory_domain", "Directory Domain", "Directory Services" ],
      [ "domain_controller", "Domain Controller", "Directory Services" ],
      [ "directory_trust", "Directory Trust", "Directory Services" ],
      [ "directory_site", "Directory Site", "Directory Services" ],

      [ "dns_service", "DNS Service", "Network Services" ],
      [ "dns_zone", "DNS Zone", "Network Services" ],
      [ "dns_forwarder", "DNS Forwarder Configuration", "Network Services" ],
      [ "dhcp_service", "DHCP Service", "Network Services" ],
      [ "dhcp_scope", "DHCP Scope", "Network Services" ],
      [ "dhcp_failover", "DHCP Failover", "Network Services" ],
      [ "print_service", "Print Service", "Network Services" ],

      [ "enterprise_application", "Enterprise Application", "Applications" ],
      [ "web_server", "Web Server", "Applications" ],
      [ "iis_website", "IIS Website", "Applications" ],
      [ "iis_application_pool", "IIS Application Pool", "Applications" ],
      [ "iis_binding", "IIS Binding", "Applications" ],
      [ "application_service", "Application Service", "Applications" ],

      [ "sql_server_instance", "SQL Server Instance", "Database Services" ],
      [ "windows_internal_database", "Windows Internal Database", "Database Services" ],
      [ "postgresql_instance", "PostgreSQL Instance", "Database Services" ],
      [ "database", "Database", "Database Services" ],

      [ "rds_deployment", "RDS Deployment", "Remote Access" ],
      [ "rds_connection_broker", "RDS Connection Broker", "Remote Access" ],
      [ "rds_session_host", "RDS Session Host", "Remote Access" ],
      [ "rds_gateway", "RDS Gateway", "Remote Access" ],
      [ "rds_web_access", "RDS Web Access", "Remote Access" ],
      [ "rds_licensing", "RDS Licensing", "Remote Access" ],
      [ "rds_collection", "RDS Collection", "Remote Access" ],
      [ "remote_access_service", "Remote Access Service", "Remote Access" ],

      [ "certificate_authority", "Certificate Authority", "Security Services" ],
      [ "network_policy_server", "Network Policy Server", "Security Services" ],
      [ "rights_management_service", "Rights Management Service", "Security Services" ],
      [ "federation_service", "Federation Service", "Security Services" ],

      [ "backup_service", "Backup Service", "Management Services" ],
      [ "update_service", "Update Service", "Management Services" ],
      [ "deployment_service", "Deployment Service", "Management Services" ],
      [ "container_service", "Container Service", "Management Services" ],
      [ "business_service", "Business Service", "Business Services" ]
    ].freeze

    RELATIONSHIP_TYPES = [
      [ "depends_on", "Depends on", "Supports" ],
      [ "runs_on", "Runs on", "Hosts" ],
      [ "hosted_on", "Hosted on", "Hosts" ],
      [ "connected_to", "Connected to", "Connected from" ],
      [ "member_of", "Member of", "Contains member" ],
      [ "contains", "Contains", "Contained in" ],
      [ "parent_of", "Parent of", "Child of" ],
      [ "authenticates_via", "Authenticates via", "Authenticates" ],
      [ "trusts", "Trusts", "Trusted by" ],
      [ "resolves_via", "Resolves via", "Resolves for" ],
      [ "replicates_to", "Replicates to", "Replicates from" ],
      [ "stores_on", "Stores on", "Stores data for" ],
      [ "uses_database", "Uses database", "Database used by" ],
      [ "protected_by", "Protected by", "Protects" ],
      [ "backed_up_by", "Backed up by", "Backs up" ],
      [ "managed_by", "Managed by", "Manages" ],
      [ "provides", "Provides", "Provided by" ],
      [ "routes_through", "Routes through", "Routes for" ],
      [ "fails_over_to", "Fails over to", "Failover target for" ],
      [ "issued_by", "Issued by", "Issues" ]
    ].freeze

    def self.install!
      raise "Catalogue installation requires development" unless
        Rails.env.development?

      raise "Duplicate CI catalogue codes" unless
        CI_TYPES.map(&:first).uniq.size == CI_TYPES.size

      raise "Duplicate relationship catalogue codes" unless
        RELATIONSHIP_TYPES.map(&:first).uniq.size ==
          RELATIONSHIP_TYPES.size

      ApplicationRecord.transaction do
        CI_TYPES.each do |code, name, category|
          record = CmdbCiType.find_or_initialize_by(code: code)

          record.assign_attributes(
            name: name,
            category: category
          )

          record.active = true if record.new_record?

          record.save! if record.new_record? || record.changed?
        end

        RELATIONSHIP_TYPES.each do |code, name, inverse_name|
          record = CmdbRelationshipType.find_or_initialize_by(
            code: code
          )

          record.assign_attributes(
            name: name,
            inverse_name: inverse_name
          )

          record.active = true if record.new_record?

          record.save! if record.new_record? || record.changed?
        end
      end

      {
        ci_types: CmdbCiType.count,
        relationship_types: CmdbRelationshipType.count
      }
    end
  end
end
