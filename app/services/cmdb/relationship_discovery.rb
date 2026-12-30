module Cmdb
  class RelationshipDiscovery
    Result = Struct.new(
      :relationships,
      :exceptions,
      :statistics,
      keyword_init: true
    )

    HOSTED_CONFIGURATION_TYPES = %w[
      DNSZone
      DNSForwarderConfiguration
      DHCPv4Scope
      DHCPv4ScopeStatistics
      DHCPExclusionRange
      SMBShare
      SMBServerConfiguration
      IISWebsite
      IISBinding
      IISApplicationPool
      SQLServerInstance
      SQLServerConfiguration
      SQLDatabase
      CertificateAuthority
      NetworkPolicyServer
      WSUSServerConfiguration
      WSUSSynchronisation
    ].freeze

    def self.call
      new.call
    end

    def initialize
      @relationships = {}
      @exceptions = []
      @statistics = Hash.new(0)

      @references = CmdbSourceReference.active.index_by do |reference|
        [
          reference.source_record_type,
          reference.source_record_id
        ]
      end

      @items = CmdbConfigurationItem.all.index_by(&:id)

      @topology = InfrastructureTopologyResource.all.to_a

      @topology_index = @topology.group_by do |record|
        [
          record.infrastructure_asset_id,
          record.resource_type,
          normalize(record.resource_key)
        ]
      end
    end

    def call
      discover_directory
      discover_services
      discover_topology
      discover_configurations

      Result.new(
        relationships: @relationships.values,
        exceptions: @exceptions,
        statistics: @statistics
      )
    end

    private

    def normalize(value)
      value.to_s.strip.downcase
    end

    def ci_for(record)
      return unless record

      reference = @references[
        [ record.class.name, record.id ]
      ]

      return unless reference

      @items[reference.cmdb_configuration_item_id]
    end

    def associated(record, model_name)
      return unless record

      associations = record.class.reflect_on_all_associations(
        :belongs_to
      ).select do |reflection|
        !reflection.polymorphic? &&
          reflection.class_name == model_name
      end

      return unless associations.size == 1

      record.public_send(associations.first.name)
    end

    def exception(record, reason, rule)
      @exceptions << {
        source_record_type: record.class.name,
        source_record_id: record.id,
        reason: reason,
        rule: rule
      }

      @statistics["exceptions"] += 1
    end

    def emit(source_record, target_record, type, rule, evidence_record: nil)
      evidence_record ||= source_record

      source = ci_for(source_record)
      target = ci_for(target_record)

      unless source && target
        exception(
          evidence_record,
          "CanonicalEndpointUnavailable",
          rule
        )
        return
      end

      if source.id == target.id
        @statistics["self_relationships_suppressed"] += 1
        return
      end

      if source.retired? || target.retired?
        exception(
          evidence_record,
          "RetiredEndpoint",
          rule
        )
        return
      end

      key = [ source.id, target.id, type ]

      evidence = {
        "source_record_type" => evidence_record.class.name,
        "source_record_id" => evidence_record.id,
        "rule" => rule
      }

      relationship = @relationships[key]

      if relationship
        unless relationship[:evidence].include?(evidence)
          relationship[:evidence] << evidence
        end

        @statistics["duplicate_candidates_consolidated"] += 1
        return
      end

      @relationships[key] = {
        source_ci_id: source.id,
        target_ci_id: target.id,
        relationship_type: type,
        family: rule.split(".").first,
        evidence: [ evidence ]
      }

      @statistics["relationships_discovered"] += 1
    end

    # --------------------------------------------------------
    # ACTIVE DIRECTORY
    # --------------------------------------------------------

    def discover_directory
      DirectoryDomain.find_each do |domain|
        forest = associated(domain, "DirectoryForest")

        if forest
          emit(
            forest,
            domain,
            "contains",
            "directory.forest_domain",
            evidence_record: domain
          )
        else
          exception(
            domain,
            "ForestAssociationUnavailable",
            "directory.forest_domain"
          )
        end

        parent = associated(domain, "DirectoryDomain")

        if parent
          emit(
            domain,
            parent,
            "member_of",
            "directory.child_domain"
          )
        end
      end

      InfrastructureAsset.find_each do |asset|
        domain = associated(asset, "DirectoryDomain")

        next unless domain

        emit(
          asset,
          domain,
          "member_of",
          "directory.computer_domain"
        )
      end

      DirectoryDomainController.find_each do |controller|
        domain = associated(
          controller,
          "DirectoryDomain"
        )

        next unless domain

        emit(
          controller,
          domain,
          "member_of",
          "directory.controller_domain"
        )
      end

      DirectoryTrust.find_each do |trust|
        associations = trust.class.reflect_on_all_associations(
          :belongs_to
        ).select do |reflection|
          !reflection.polymorphic? &&
            reflection.class_name == "DirectoryDomain"
        end

        domains = associations.filter_map do |reflection|
          trust.public_send(reflection.name)
        end.uniq(&:id)

        if domains.empty?
          exception(
            trust,
            "TrustDomainAssociationUnavailable",
            "directory.trust_membership"
          )
        end

        domains.each do |domain|
          emit(
            trust,
            domain,
            "member_of",
            "directory.trust_membership"
          )
        end

        # Do not infer the direction or transitivity
        # of a domain-to-domain trust.
      end
    end

    # --------------------------------------------------------
    # INFRASTRUCTURE SERVICES
    # --------------------------------------------------------

    def discover_services
      InfrastructureServiceInstance.find_each do |service|
        asset = associated(
          service,
          "InfrastructureAsset"
        )

        if asset
          emit(
            service,
            asset,
            "runs_on",
            "services.installed_service_host"
          )
        else
          exception(
            service,
            "ServiceHostUnavailable",
            "services.installed_service_host"
          )
        end
      end
    end

    # --------------------------------------------------------
    # HYPER-V AND VIRTUALISATION
    # --------------------------------------------------------

    def topology_record(asset_id, type, key)
      return if key.blank?

      matches = @topology_index.fetch(
        [ asset_id, type, normalize(key) ],
        []
      )

      matches.first if matches.size == 1
    end

    def discover_topology
      @topology.each do |record|
        asset = associated(
          record,
          "InfrastructureAsset"
        )

        unless asset
          exception(
            record,
            "TopologyHostUnavailable",
            "virtualisation.host"
          )
          next
        end

        case record.resource_type
        when "HyperVHost"
          # Already consolidated with the infrastructure CI.
          @statistics["hyperv_host_identities_consolidated"] += 1

        when "VirtualMachine"
          emit(
            record,
            asset,
            "hosted_on",
            "virtualisation.vm_host"
          )

        when "VirtualSwitch"
          emit(
            record,
            asset,
            "hosted_on",
            "virtualisation.switch_host"
          )

        when "HostVolume"
          emit(
            record,
            asset,
            "hosted_on",
            "storage.volume_host"
          )

        when "VirtualNetworkAdapter", "VirtualDisk"
          discover_vm_component(record, asset)

        when "FailoverCluster", "ClusterNode", "ClusterGroup"
          exception(
            record,
            "ClusterMembershipRequiresExplicitEvidence",
            "virtualisation.cluster"
          )

        else
          exception(
            record,
            "UnsupportedTopologyRelationship",
            "virtualisation.other"
          )
        end
      end
    end

    def discover_vm_component(record, asset)
      properties = record.properties || {}

      vm_key = properties["vm_id"].presence ||
        record.parent_key

      vm = topology_record(
        asset.id,
        "VirtualMachine",
        vm_key
      )

      if vm
        emit(
          record,
          vm,
          "member_of",
          "virtualisation.vm_component"
        )
      else
        exception(
          record,
          "VirtualMachineIdentityUnresolved",
          "virtualisation.vm_component"
        )
      end

      return unless record.resource_type ==
        "VirtualNetworkAdapter"

      switch_id = properties["switch_id"].presence

      switch = topology_record(
        asset.id,
        "VirtualSwitch",
        switch_id
      )

      if switch
        emit(
          record,
          switch,
          "connected_to",
          "virtualisation.adapter_switch"
        )
      elsif switch_id.present?
        exception(
          record,
          "VirtualSwitchIdentityUnresolved",
          "virtualisation.adapter_switch"
        )
      elsif properties["switch_name"].present?
        exception(
          record,
          "SwitchNameOnlyEvidence",
          "virtualisation.adapter_switch"
        )
      else
        @statistics["adapters_without_switch_identity"] += 1
      end
    end

    # --------------------------------------------------------
    # ENTERPRISE CONFIGURATION
    # --------------------------------------------------------

    def discover_configurations
      InfrastructureConfigurationResource.find_each do |record|
        asset = associated(
          record,
          "InfrastructureAsset"
        )

        unless asset
          exception(
            record,
            "ConfigurationAssetUnavailable",
            "configuration.asset"
          )
          next
        end

        if HOSTED_CONFIGURATION_TYPES.include?(
          record.resource_type
        )
          emit(
            record,
            asset,
            "hosted_on",
            "configuration.resource_host"
          )
        else
          # The reporting asset is not necessarily the
          # actual hosting or dependency endpoint.
          exception(
            record,
            "ReportingAssociationOnly",
            "configuration.explicit_dependency_required"
          )
        end
      end
    end
  end
end
