module Cmdb
  class ClassificationMapper
    class UnsupportedClassification < StandardError; end

    SERVICE_TYPES = {
      "hyperv" => "hyperv_host",
      "failover_cluster" => "failover_cluster",
      "dns" => "dns_service",
      "dhcp" => "dhcp_service",
      "ad_ds" => "domain_controller",
      "ad_cs" => "certificate_authority",
      "ad_rms" => "rights_management_service",
      "ad_fs" => "federation_service",
      "file_services" => "application_service",
      "dfs" => "application_service",
      "iis" => "web_server",
      "rds" => "rds_deployment",
      "rds_broker" => "rds_connection_broker",
      "rds_session_host" => "rds_session_host",
      "rds_gateway" => "rds_gateway",
      "rds_web_access" => "rds_web_access",
      "rds_licensing" => "rds_licensing",
      "sql_server" => "sql_server_instance",
      "windows_internal_database" => "windows_internal_database",
      "postgresql" => "postgresql_instance",
      "wsus" => "update_service",
      "backup" => "backup_service",
      "remote_access" => "remote_access_service",
      "print_services" => "print_service",
      "containers" => "container_service",
      "wds" => "deployment_service"
    }.freeze

    TOPOLOGY_TYPES = {
      "HyperVHost" => "hyperv_host",
      "VirtualMachine" => "virtual_machine",
      "VirtualSwitch" => "virtual_switch",
      "VirtualNetworkAdapter" => "virtual_network_adapter",
      "VirtualDisk" => "virtual_disk",
      "HostVolume" => "host_volume",
      "FailoverCluster" => "failover_cluster",
      "ClusterNode" => "cluster_node",
      "ClusterGroup" => "cluster_group"
    }.freeze

    CONFIGURATION_TYPES = {
      "DNSZone" => "dns_zone",
      "DNSForwarderConfiguration" => "dns_forwarder",
      "DHCPv4Scope" => "dhcp_scope",
      "DHCPv4ScopeStatistics" => "dhcp_scope",
      "DHCPExclusionRange" => "dhcp_scope",
      "DHCPFailover" => "dhcp_failover",
      "SMBShare" => "smb_share",
      "SMBServerConfiguration" => "application_service",
      "RDSService" => "application_service",
      "RDSDeploymentServer" => "rds_deployment",
      "RDSSessionCollection" => "rds_collection",
      "RDSSessionHost" => "rds_session_host",
      "IISWebsite" => "iis_website",
      "IISBinding" => "iis_binding",
      "IISApplicationPool" => "iis_application_pool",
      "SQLServerInstance" => "sql_server_instance",
      "SQLServerConfiguration" => "sql_server_instance",
      "SQLDatabase" => "database",
      "CertificateAuthority" => "certificate_authority",
      "DFSNamespace" => "dfs_namespace",
      "DFSFolder" => "dfs_folder",
      "DFSFolderTarget" => "dfs_folder_target",
      "DFSReplicationMembership" => "dfs_replication",
      "NetworkPolicyServer" => "network_policy_server",
      "WSUSServerConfiguration" => "update_service",
      "WSUSSynchronisation" => "update_service"
    }.freeze

    def self.call(record)
      case record.class.name
      when "DirectoryForest"
        "directory_forest"
      when "DirectoryDomain"
        "directory_domain"
      when "DirectoryDomainController"
        "domain_controller"
      when "DirectoryTrust"
        "directory_trust"
      when "InfrastructureAsset"
        asset_classification(record)
      when "InfrastructureServiceInstance"
        lookup(
          SERVICE_TYPES,
          record.infrastructure_service_type.code
        )
      when "InfrastructureTopologyResource"
        lookup(TOPOLOGY_TYPES, record.resource_type)
      when "InfrastructureConfigurationResource"
        if record.respond_to?(:windows_internal_database?) &&
           record.windows_internal_database?
          "windows_internal_database"
        else
          lookup(CONFIGURATION_TYPES, record.resource_type)
        end
      else
        raise UnsupportedClassification,
              "Unsupported model: #{record.class.name}"
      end
    end

    def self.asset_classification(record)
      type = record.asset_type.to_s.downcase
      os = record.operating_system.to_s.downcase

      return "windows_server" if type == "windows server"
      return "windows_workstation" if type == "windows workstation"
      return "linux_server" if type == "linux server"
      return "linux_workstation" if type == "linux workstation"

      return "network_switch" if type.include?("switch")
      return "router" if type.include?("router")
      return "firewall" if type.include?("firewall")
      return "nas" if type == "nas"
      return "storage_appliance" if type.include?("storage")

      return "windows_server" if os.include?("windows server")

      "unclassified_computer"
    end

    def self.lookup(mapping, value)
      mapping.fetch(value.to_s) do
        raise UnsupportedClassification,
              "Unsupported classification: #{value}"
      end
    end
  end
end
