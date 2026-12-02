class CmdbConfigurationItem < ApplicationRecord
  STATUSES = %w[Planned Active Inactive Retired Unknown].freeze

  ENVIRONMENTS = %w[
    Production Development Test Staging
    DisasterRecovery Lab Unknown
  ].freeze

  CRITICALITIES = %w[
    Critical High Medium Low Unknown
  ].freeze

  MANAGEMENT_SOURCES = %w[
    Manual Discovered Reconciled
  ].freeze

  belongs_to :cmdb_ci_type

  has_many :cmdb_source_references,
           dependent: :restrict_with_exception

  has_many :outgoing_relationships,
           class_name: "CmdbRelationship",
           foreign_key: :source_ci_id,
           dependent: :restrict_with_exception

  has_many :incoming_relationships,
           class_name: "CmdbRelationship",
           foreign_key: :target_ci_id,
           dependent: :restrict_with_exception

  has_many :cmdb_service_dependencies,
           dependent: :restrict_with_exception

  has_many :cmdb_business_services,
           through: :cmdb_service_dependencies

  has_many :cmdb_lifecycle_events,
           dependent: :restrict_with_exception

  has_many :cmdb_reconciliation_events,
           dependent: :restrict_with_exception

  before_validation :normalise_identity

  validates :ci_identifier, :name, :canonical_key,
            presence: true

  validates :ci_identifier, :canonical_key,
            uniqueness: true,
            length: { maximum: 255 }

  validates :name, length: { maximum: 255 }

  validates :status, inclusion: { in: STATUSES }

  validates :environment,
            inclusion: { in: ENVIRONMENTS }

  validates :criticality,
            inclusion: { in: CRITICALITIES }

  validates :management_source,
            inclusion: { in: MANAGEMENT_SOURCES }

  validate :valid_discovery_chronology

  scope :active, -> { where(status: "Active") }
  scope :retired, -> { where(status: "Retired") }
  scope :ordered, -> { order(:name, :id) }

  def retired?
    status == "Retired"
  end

  private

  def normalise_identity
    self.ci_identifier = ci_identifier.to_s.strip
    self.canonical_key = canonical_key.to_s.strip.downcase
    self.name = name.to_s.strip

    self.fqdn = fqdn.to_s.strip.downcase.delete_suffix(".").presence
  end

  def valid_discovery_chronology
    return unless first_discovered_at && last_discovered_at

    if last_discovered_at < first_discovered_at
      errors.add(:last_discovered_at, "precedes first discovery")
    end
  end
end
