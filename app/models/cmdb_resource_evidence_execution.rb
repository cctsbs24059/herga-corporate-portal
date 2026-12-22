class CmdbResourceEvidenceExecution < ApplicationRecord
  belongs_to :enterprise_monitoring_collector
  belongs_to :enterprise_monitoring_target
  belongs_to :submitted_by, class_name: "User"

  has_many :cmdb_resource_evidence_observations,
    dependent: :restrict_with_exception

  validates :execution_identifier,
    presence: true,
    uniqueness: {
      scope: :enterprise_monitoring_collector_id
    }

  validates :source_sha256,
    format: { with: /\A[0-9a-f]{64}\z/ }

  validates :signature,
    format: { with: /\A[0-9a-f]{64}\z/ }

  validates :platform,
    inclusion: { in: %w[Windows HyperV] }

  validates :schema_version,
    inclusion: { in: [ 1 ] }

  validates :raw_content, :observed_at,
    :received_at, presence: true

  validates :observation_count,
    numericality: {
      only_integer: true,
      greater_than: 0
    }

  validate :content_integrity

  before_update :prevent_modification
  before_destroy :prevent_modification

  private

  def content_integrity
    return if raw_content.blank?

    unless Digest::SHA256.hexdigest(raw_content) == source_sha256
      errors.add(:source_sha256, "does not match evidence content")
    end
  end

  def prevent_modification
    errors.add(:base, "Evidence execution is append-only")
    throw :abort
  end
end
