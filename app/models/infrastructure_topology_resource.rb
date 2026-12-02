class InfrastructureTopologyResource < ApplicationRecord
  RESOURCE_TYPES = %w[
    HyperVHost
    VirtualMachine
    VirtualSwitch
    VirtualNetworkAdapter
    VirtualDisk
    HostVolume
    FailoverCluster
    ClusterNode
    ClusterGroup
  ].freeze

  belongs_to :infrastructure_asset

  belongs_to :last_discovery_run,
             class_name: "InfrastructureTopologyRun"

  validates :resource_type,
            inclusion: { in: RESOURCE_TYPES }

  validates :resource_key, :name, presence: true

  validates :resource_key,
            uniqueness: {
              scope: [
                :infrastructure_asset_id,
                :resource_type
              ]
            }

  scope :virtual_machines, -> {
    where(resource_type: "VirtualMachine")
  }

  scope :hyperv_hosts, -> {
    where(resource_type: "HyperVHost")
  }

  scope :virtual_switches, -> {
    where(resource_type: "VirtualSwitch")
  }

  scope :virtual_disks, -> {
    where(resource_type: "VirtualDisk")
  }
end
