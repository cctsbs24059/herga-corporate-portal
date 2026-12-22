module Cmdb
  class ResourceIdentityContract
    VERSION = "1.0".freeze

    IDENTITY_FIELDS = {
      "DirectoryForest" => %w[name],
      "DirectoryDomain" => %w[dns_name],
      "InfrastructureServiceInstance" => %w[host instance_key],
      "DNSZone" => %w[host external_id],
      "DNSForwarderConfiguration" => %w[host external_id],
      "SMBShare" => %w[host scope_name name],
      "DFSNamespace" => %w[host external_id],
      "DFSFolder" => %w[host external_id],
      "DFSFolderTarget" => %w[host external_id],
      "DFSReplicationMembership" => %w[host external_id],
      "IISApplicationPool" => %w[host external_id],
      "IISWebsite" => %w[host external_id],
      "IISBinding" => %w[host external_id],
      "SQLServerInstance" => %w[host external_id],
      "CertificateAuthority" => %w[host external_id],
      "NetworkPolicyServer" => %w[host external_id],
      "VirtualMachine" => %w[host resource_key],
      "VirtualDisk" => %w[host resource_key],
      "VirtualNetworkAdapter" => %w[host resource_key],
      "VirtualSwitch" => %w[host resource_key],
      "HostVolume" => %w[host resource_key]
    }.transform_values(&:freeze).freeze

    TOPOLOGY_TYPES = %w[
      VirtualMachine
      VirtualDisk
      VirtualNetworkAdapter
      VirtualSwitch
      HostVolume
    ].freeze

    def self.normalise(value)
      value.to_s.strip.downcase
    end

    def self.identity(resource_type:, attributes:)
      type = resource_type.to_s
      fields = IDENTITY_FIELDS[type]

      return nil unless fields
      return nil unless attributes.is_a?(Hash)

      attributes = attributes.transform_keys(&:to_s)

      values = fields.map do |field|
        normalise(attributes[field])
      end

      return nil if values.any?(&:empty?)

      [ type, *values ]
    end

    def self.compare(resource_type:, expected:, observed:)
      expected_identity = identity(
        resource_type: resource_type,
        attributes: expected
      )

      observed_identity = identity(
        resource_type: resource_type,
        attributes: observed
      )

      classification =
        if expected_identity.nil?
          "ExpectedIdentityIncomplete"
        elsif observed_identity.nil?
          "ObservedIdentityIncomplete"
        elsif expected_identity != observed_identity
          "ResourceIdentityMismatch"
        else
          "ExactResourceIdentity"
        end

      {
        policy_version: VERSION,
        resource_type: resource_type,
        classification: classification,
        resource_identity_verified:
          classification == "ExactResourceIdentity",
        technical_lifecycle_verified: false,
        operational_health_verified: false,
        automatic_activation_authorised: false
      }
    end

    def self.virtual_disk_key(
      vm_id:,
      controller_type:,
      controller_number:,
      controller_location:
    )
      return nil unless controller_number.is_a?(Integer)
      return nil unless controller_location.is_a?(Integer)
      return nil if controller_number.negative?
      return nil if controller_location.negative?

      parts = [
        vm_id,
        controller_type,
        controller_number,
        controller_location
      ].map { |value| normalise(value) }

      return nil if parts.any?(&:empty?)

      parts.join("/")
    end

    def self.virtual_adapter_key(vm_id:, adapter_id:)
      parts = [ vm_id, adapter_id ].map do |value|
        normalise(value)
      end

      return nil if parts.any?(&:empty?)

      parts.join("/")
    end
  end
end
