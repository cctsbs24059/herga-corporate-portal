class CreateInfrastructureServiceDiscoveryFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :infrastructure_service_types do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.text :description
      t.timestamps
    end

    add_index :infrastructure_service_types, :code, unique: true

    create_table :infrastructure_discovery_collectors do |t|
      t.string :name, null: false
      t.string :collector_type, null: false
      t.string :status, null: false, default: "Active"
      t.datetime :last_seen_at
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :infrastructure_discovery_collectors,
              :name,
              unique: true

    create_table :infrastructure_service_discovery_runs do |t|
      t.references :infrastructure_discovery_collector,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_isdr_collector" }

      t.string :execution_identifier, null: false
      t.string :source_digest, null: false
      t.string :status, null: false, default: "Pending"
      t.datetime :started_at
      t.datetime :completed_at
      t.integer :targets_total, null: false, default: 0
      t.integer :targets_successful, null: false, default: 0
      t.integer :targets_partial, null: false, default: 0
      t.integer :targets_failed, null: false, default: 0
      t.integer :targets_unmatched, null: false, default: 0
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :infrastructure_service_discovery_runs,
              :execution_identifier,
              unique: true,
              name: "idx_isdr_execution"

    add_index :infrastructure_service_discovery_runs,
              :source_digest,
              unique: true,
              name: "idx_isdr_digest"

    create_table :infrastructure_service_instances do |t|
      t.references :infrastructure_asset,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_isi_asset" }

      t.references :infrastructure_service_type,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_isi_type" }

      t.references :last_discovery_run,
                   foreign_key: {
                     to_table: :infrastructure_service_discovery_runs
                   },
                   index: { name: "idx_isi_last_run" }

      t.string :instance_key, null: false
      t.string :name, null: false
      t.string :status, null: false, default: "Unknown"
      t.string :source, null: false
      t.datetime :first_observed_at
      t.datetime :last_observed_at
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :infrastructure_service_instances,
              [
                :infrastructure_asset_id,
                :infrastructure_service_type_id,
                :instance_key
              ],
              unique: true,
              name: "idx_isi_unique_identity"

    create_table :infrastructure_service_observations do |t|
      t.references :infrastructure_service_discovery_run,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_iso_run" }

      t.references :infrastructure_asset,
                   foreign_key: true,
                   index: { name: "idx_iso_asset" }

      t.string :target_hostname, null: false
      t.string :status, null: false
      t.datetime :observed_at, null: false
      t.jsonb :hardware, null: false, default: {}
      t.jsonb :operating_system, null: false, default: {}
      t.jsonb :installed_features, null: false, default: []
      t.jsonb :windows_services, null: false, default: []
      t.jsonb :diagnostics, null: false, default: []
      t.timestamps
    end

    add_index :infrastructure_service_observations,
              [
                :infrastructure_service_discovery_run_id,
                :target_hostname
              ],
              unique: true,
              name: "idx_iso_run_target"
  end
end
