class CreateInfrastructureVirtualisationTopology < ActiveRecord::Migration[8.1]
  def change
    create_table :infrastructure_topology_runs do |t|
      t.references :infrastructure_discovery_collector,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_itr_collector" }

      t.string :execution_identifier, null: false
      t.string :source_digest, null: false
      t.string :status, null: false

      t.integer :targets_total, null: false, default: 0
      t.integer :targets_successful, null: false, default: 0
      t.integer :targets_partial, null: false, default: 0
      t.integer :targets_failed, null: false, default: 0
      t.integer :targets_unmatched, null: false, default: 0

      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :infrastructure_topology_runs,
              :execution_identifier, unique: true,
              name: "idx_itr_execution"

    add_index :infrastructure_topology_runs,
              :source_digest, unique: true,
              name: "idx_itr_digest"

    create_table :infrastructure_topology_resources do |t|
      t.references :infrastructure_asset,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_itres_asset" }

      t.references :last_discovery_run,
                   null: false,
                   foreign_key: {
                     to_table: :infrastructure_topology_runs
                   },
                   index: { name: "idx_itres_run" }

      t.string :resource_type, null: false
      t.string :resource_key, null: false
      t.string :name, null: false
      t.string :parent_key
      t.jsonb :properties, null: false, default: {}
      t.datetime :first_observed_at, null: false
      t.datetime :last_observed_at, null: false
      t.timestamps
    end

    add_index :infrastructure_topology_resources,
              [
                :infrastructure_asset_id,
                :resource_type,
                :resource_key
              ],
              unique: true,
              name: "idx_itres_identity"

    add_index :infrastructure_topology_resources,
              :resource_type,
              name: "idx_itres_type"

    create_table :infrastructure_topology_observations do |t|
      t.references :infrastructure_topology_run,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_ito_run" }

      t.references :infrastructure_asset,
                   foreign_key: true,
                   index: { name: "idx_ito_asset" }

      t.string :target_hostname, null: false
      t.string :status, null: false
      t.datetime :observed_at, null: false
      t.jsonb :resources, null: false, default: []
      t.jsonb :diagnostics, null: false, default: []
      t.timestamps
    end

    add_index :infrastructure_topology_observations,
              [ :infrastructure_topology_run_id, :target_hostname ],
              unique: true,
              name: "idx_ito_target"
  end
end
