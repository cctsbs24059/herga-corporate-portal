class CreateCmdbResourceEvidenceFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :cmdb_resource_collector_scopes do |t|
      t.references :enterprise_collector_target,
        null: false,
        foreign_key: true,
        index: { name: "idx_crcs_collector_target" }

      t.references :cmdb_configuration_item,
        null: false,
        foreign_key: true,
        index: { name: "idx_crcs_configuration_item" }

      t.references :cmdb_source_reference,
        null: false,
        foreign_key: true,
        index: { name: "idx_crcs_source_reference" }

      t.references :registered_by,
        null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.string :status, null: false, default: "Pending"
      t.text :rationale, null: false
      t.datetime :approved_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :cmdb_resource_collector_scopes,
      [
        :enterprise_collector_target_id,
        :cmdb_source_reference_id
      ],
      unique: true,
      name: "uidx_crcs_target_reference"

    add_check_constraint :cmdb_resource_collector_scopes,
      "status IN ('Pending', 'Active', 'Revoked')",
      name: "chk_crcs_status"

    add_check_constraint :cmdb_resource_collector_scopes,
      "status <> 'Active' OR " \
      "(approved_by_id IS NOT NULL AND " \
      "approved_at IS NOT NULL AND " \
      "approved_by_id <> registered_by_id AND " \
      "revoked_at IS NULL)",
      name: "chk_crcs_independent_approval"

    add_check_constraint :cmdb_resource_collector_scopes,
      "status <> 'Revoked' OR revoked_at IS NOT NULL",
      name: "chk_crcs_revocation"

    create_table :cmdb_resource_evidence_executions do |t|
      t.references :enterprise_monitoring_collector,
        null: false,
        foreign_key: true,
        index: { name: "idx_cree_collector" }

      t.references :enterprise_monitoring_target,
        null: false,
        foreign_key: true,
        index: { name: "idx_cree_target" }

      t.references :submitted_by,
        null: false,
        foreign_key: { to_table: :users }

      t.string :execution_identifier, null: false
      t.string :source_sha256, null: false, limit: 64
      t.string :platform, null: false
      t.integer :schema_version, null: false
      t.datetime :observed_at, null: false
      t.datetime :received_at, null: false
      t.integer :observation_count, null: false

      t.text :raw_content, null: false
      t.string :signature, null: false, limit: 64

      t.timestamps
    end

    add_index :cmdb_resource_evidence_executions,
      [
        :enterprise_monitoring_collector_id,
        :execution_identifier
      ],
      unique: true,
      name: "uidx_cree_collector_execution"

    add_check_constraint :cmdb_resource_evidence_executions,
      "observation_count > 0",
      name: "chk_cree_observation_count"

    add_check_constraint :cmdb_resource_evidence_executions,
      "observed_at <= received_at",
      name: "chk_cree_observation_timestamp"

    add_check_constraint :cmdb_resource_evidence_executions,
      "source_sha256 ~ '^[0-9a-f]{64}$'",
      name: "chk_cree_source_digest"

    create_table :cmdb_resource_evidence_observations do |t|
      t.references :cmdb_resource_evidence_execution,
        null: false,
        foreign_key: true,
        index: { name: "idx_creo_execution" }

      t.references :cmdb_resource_collector_scope,
        null: false,
        foreign_key: true,
        index: { name: "idx_creo_scope" }

      t.references :cmdb_configuration_item,
        null: false,
        foreign_key: true,
        index: { name: "idx_creo_configuration_item" }

      t.references :cmdb_source_reference,
        null: false,
        foreign_key: true,
        index: { name: "idx_creo_source_reference" }

      t.string :source_record_type, null: false
      t.string :external_identifier, null: false
      t.string :canonical_key, null: false
      t.datetime :observed_at, null: false

      t.jsonb :observation, null: false, default: {}

      t.string :verification_status,
        null: false,
        default: "AuthenticatedPendingVerification"

      t.timestamps
    end

    add_index :cmdb_resource_evidence_observations,
      [
        :cmdb_resource_evidence_execution_id,
        :cmdb_source_reference_id
      ],
      unique: true,
      name: "uidx_creo_execution_reference"

    add_check_constraint :cmdb_resource_evidence_observations,
      "verification_status = 'AuthenticatedPendingVerification'",
      name: "chk_creo_initial_verification_status"
  end
end
