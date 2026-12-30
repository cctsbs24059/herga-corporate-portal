class InfrastructureDiscoveryTarget < ApplicationRecord
  PROTOCOLS = %w[SSH SNMPv3 WinRM API].freeze

  TARGET_TYPES = [
    "Linux Server",
    "Linux Workstation",
    "Windows Server",
    "Network Switch",
    "Router",
    "Firewall",
    "NAS",
    "Storage Appliance",
    "Other"
  ].freeze

  STATUSES = %w[Active Disabled Retired].freeze

  belongs_to :infrastructure_asset, optional: true

  validates :hostname, presence: true, length: { maximum: 253 }

  validates :protocol, inclusion: { in: PROTOCOLS }

  validates :target_type, inclusion: { in: TARGET_TYPES }

  validates :status, inclusion: { in: STATUSES }

  validates :port, numericality: {
    only_integer: true,
    greater_than: 0,
    less_than_or_equal_to: 65535
  }

  validates :hostname, uniqueness: {
    scope: [ :protocol, :port ],
    case_sensitive: false
  }

  validates :hostname, format: {
    with: /\A[a-z0-9][a-z0-9.:-]*\z/i
  }

  before_validation :normalise_identity

  scope :active, -> { where(status: "Active") }

  scope :enabled, -> {
    active.where(discovery_enabled: true)
  }

  scope :linux, -> {
    where(target_type: [ "Linux Server", "Linux Workstation" ])
  }

  private

  def normalise_identity
    self.hostname = hostname.to_s.strip.downcase.delete_suffix(".")
  end
end
