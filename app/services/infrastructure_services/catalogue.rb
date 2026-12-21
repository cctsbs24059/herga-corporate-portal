module InfrastructureServices
  class Catalogue
    TYPES = [
      [ "hyperv", "Hyper-V", "Virtualisation" ],
      [ "failover_cluster", "Failover Clustering", "Availability" ],
      [ "dns", "DNS Server", "Network Services" ],
      [ "dhcp", "DHCP Server", "Network Services" ],
      [ "ad_ds", "Active Directory Domain Services", "Directory Services" ],
      [ "ad_cs", "Active Directory Certificate Services", "Security" ],
      [ "ad_rms", "Active Directory Rights Management", "Security" ],
      [ "ad_fs", "Active Directory Federation Services", "Identity" ],
      [ "file_services", "File and Storage Services", "Storage" ],
      [ "dfs", "Distributed File System", "Storage" ],
      [ "iis", "Internet Information Services", "Web Services" ],
      [ "rds", "Remote Desktop Services", "Remote Access" ],
      [ "rds_broker", "RDS Connection Broker", "Remote Access" ],
      [ "rds_session_host", "RDS Session Host", "Remote Access" ],
      [ "rds_gateway", "RDS Gateway", "Remote Access" ],
      [ "rds_web_access", "RDS Web Access", "Remote Access" ],
      [ "rds_licensing", "RDS Licensing", "Remote Access" ],
      [ "sql_server", "Microsoft SQL Server", "Database" ],
      [ "windows_internal_database", "Windows Internal Database", "Database" ],
      [ "postgresql", "PostgreSQL", "Database" ],
      [ "wsus", "Windows Server Update Services", "Management" ],
      [ "backup", "Windows Server Backup", "Recovery" ],
      [ "remote_access", "Windows Remote Access", "Network Services" ],
      [ "print_services", "Print Services", "Enterprise Services" ],
      [ "containers", "Windows Containers", "Virtualisation" ],
      [ "wds", "Windows Deployment Services", "Management" ]
    ].freeze

    def self.install!
      InfrastructureServiceType.transaction do
        TYPES.each do |code, name, category|
          record = InfrastructureServiceType.find_or_initialize_by(
            code: code
          )

          record.update!(
            name: name,
            category: category
          )
        end
      end
    end
  end
end
