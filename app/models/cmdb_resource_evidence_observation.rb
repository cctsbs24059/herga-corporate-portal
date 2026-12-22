class CmdbResourceEvidenceObservation < ApplicationRecord
  belongs_to :cmdb_resource_evidence_execution
  belongs_to :cmdb_resource_collector_scope
  belongs_to :cmdb_configuration_item
  belongs_to :cmdb_source_reference

  validates :source_record_type,
    :external_identifier,
    :canonical_key,
    :observed_at,
    presence: true

  validates :verification_status,
    inclusion: {
      in: [ "AuthenticatedPendingVerification" ]
    }

  validates :cmdb_source_reference_id,
    uniqueness: {
      scope: :cmdb_resource_evidence_execution_id
    }

  validate :consistent_scope

  before_update :prevent_modification
  before_destroy :prevent_modification

  private

  def consistent_scope
    return unless cmdb_resource_collector_scope

    scope = cmdb_resource_collector_scope

    unless scope.cmdb_configuration_item_id ==
           cmdb_configuration_item_id &&
           scope.cmdb_source_reference_id ==
           cmdb_source_reference_id

      errors.add(:base, "Resource observation scope mismatch")
    end
  end

  def prevent_modification
    errors.add(:base, "Resource observation is append-only")
    throw :abort
  end
end
