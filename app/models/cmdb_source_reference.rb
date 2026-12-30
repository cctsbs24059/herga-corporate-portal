class CmdbSourceReference < ApplicationRecord
  SOURCE_RECORD_TYPES = {
    "ActiveDirectory" => %w[
      DirectoryForest
      DirectoryDomain
      DirectoryDomainController
      DirectoryTrust
    ].freeze,

    "Infrastructure" => %w[
      InfrastructureAsset
    ].freeze,

    "InfrastructureServices" => %w[
      InfrastructureServiceInstance
    ].freeze,

    "Virtualisation" => %w[
      InfrastructureTopologyResource
    ].freeze,

    "EnterpriseConfiguration" => %w[
      InfrastructureConfigurationResource
    ].freeze
  }.freeze

  STATUSES = %w[Active Missing Retired].freeze

  belongs_to :cmdb_configuration_item

  belongs_to :last_reconciliation_run,
             class_name: "CmdbReconciliationRun",
             optional: true

  validates :source_system,
            inclusion: { in: SOURCE_RECORD_TYPES.keys }

  validates :source_record_type,
            :first_seen_at,
            :last_seen_at,
            presence: true

  validates :source_record_id,
            numericality: {
              only_integer: true,
              greater_than: 0
            },
            uniqueness: {
              scope: [ :source_system, :source_record_type ]
            }

  validates :status, inclusion: { in: STATUSES }

  validate :approved_source_type
  validate :valid_observation_chronology

  scope :active, -> { where(status: "Active") }

  def source_record
    return unless approved_source?

    source_record_type.constantize.find_by(
      id: source_record_id
    )
  end

  def approved_source?
    SOURCE_RECORD_TYPES.fetch(
      source_system, []
    ).include?(source_record_type)
  end

  private

  def approved_source_type
    unless approved_source?
      errors.add(:source_record_type, "is not an approved source")
    end
  end

  def valid_observation_chronology
    return unless first_seen_at && last_seen_at

    if last_seen_at < first_seen_at
      errors.add(:last_seen_at, "precedes first observation")
    end
  end
end
