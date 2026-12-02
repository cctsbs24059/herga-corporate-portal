module InfrastructureServices
  class WindowsRoleMapping
    FEATURE_MAP = {
      "Hyper-V" => "hyperv",
      "Failover-Clustering" => "failover_cluster",
      "DNS" => "dns",
      "DHCP" => "dhcp",
      "AD-Domain-Services" => "ad_ds",
      "AD-Certificate" => "ad_cs",
      "ADRMS" => "ad_rms",
      "ADFS-Federation" => "ad_fs",
      "FS-FileServer" => "file_services",
      "FS-DFS-Namespace" => "dfs",
      "FS-DFS-Replication" => "dfs",
      "Web-Server" => "iis",
      "Remote-Desktop-Services" => "rds",
      "RDS-Connection-Broker" => "rds_broker",
      "RDS-RD-Server" => "rds_session_host",
      "RDS-Gateway" => "rds_gateway",
      "RDS-Web-Access" => "rds_web_access",
      "RDS-Licensing" => "rds_licensing",
      "UpdateServices" => "wsus",
      "Windows-Server-Backup" => "backup",
      "RemoteAccess" => "remote_access",
      "Print-Services" => "print_services",
      "Containers" => "containers",
      "WDS" => "wds"
    }.freeze

    def self.service_code(feature)
      FEATURE_MAP[feature.to_s]
    end
  end
end
