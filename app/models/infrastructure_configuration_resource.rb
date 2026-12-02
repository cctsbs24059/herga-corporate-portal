class InfrastructureConfigurationResource < ApplicationRecord
  RESOURCE_FAMILIES = {
    "DNSZone" => "DNS",
    "DNSForwarderConfiguration" => "DNS",

    "DHCPv4Scope" => "DHCP",
    "DHCPv4ScopeStatistics" => "DHCP",
    "DHCPExclusionRange" => "DHCP",
    "DHCPFailover" => "DHCP",

    "SMBShare" => "File Services",
    "SMBServerConfiguration" => "File Services",

    "RDSService" => "Remote Desktop Services",
    "RDSDeploymentServer" => "Remote Desktop Services",
    "RDSSessionCollection" => "Remote Desktop Services",
    "RDSSessionHost" => "Remote Desktop Services",

    "IISWebsite" => "Web Services",
    "IISBinding" => "Web Services",
    "IISApplicationPool" => "Web Services",

    "SQLServerInstance" => "Database Services",
    "SQLServerConfiguration" => "Database Services",
    "SQLDatabase" => "Database Services",

    "CertificateAuthority" => "Certificate Services",

    "DFSNamespace" => "Distributed File Services",
    "DFSFolder" => "Distributed File Services",
    "DFSFolderTarget" => "Distributed File Services",
    "DFSReplicationMembership" => "Distributed File Services",

    "NetworkPolicyServer" => "Network Policy Services",

    "WSUSServerConfiguration" => "Update Services",
    "WSUSSynchronisation" => "Update Services"
  }.freeze

  RESOURCE_TYPES = RESOURCE_FAMILIES.keys.freeze

  belongs_to :infrastructure_asset

  belongs_to :last_discovery_run,
             class_name: "InfrastructureConfigurationRun"

  validates :resource_type,
            inclusion: { in: RESOURCE_TYPES }

  validates :external_id, :name,
            :first_observed_at, :last_observed_at,
            presence: true

  validates :external_id,
            uniqueness: {
              scope: [
                :infrastructure_asset_id,
                :resource_type
              ]
            }

  scope :dns, -> { where(resource_type: %w[
    DNSZone DNSForwarderConfiguration
  ]) }

  scope :dhcp, -> { where(resource_type: %w[
    DHCPv4Scope DHCPv4ScopeStatistics
    DHCPExclusionRange DHCPFailover
  ]) }

  scope :smb, -> { where(resource_type: %w[
    SMBShare SMBServerConfiguration
  ]) }

  scope :websites, -> { where(resource_type: "IISWebsite") }

  scope :certification_authorities, -> {
    where(resource_type: "CertificateAuthority")
  }

  scope :database_instances, -> {
    where(resource_type: "SQLServerInstance")
  }

  def service_family
    RESOURCE_FAMILIES.fetch(resource_type)
  end

  def windows_internal_database?
    resource_type == "SQLServerInstance" &&
      external_id.in?(%w[
        microsoft##wid microsoft##ssee
      ])
  end
end
