class CreateInfrastructureConfigurationInventory < ActiveRecord::Migration[8.1]
  def change
    create_table :infrastructure_configuration_runs do |t|
      t.references :infrastructure_discovery_collector,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_ic_runs_collector" }

      t.string :execution_identifier, null: false
      t.string :source_digest, null: false
      t.string :status, null: false

      t.datetime :started_at, null: false
      t.datetime :completed_at, null: false

      t.integer :targets_total, null: false, default: 0
      t.integer :targets_successful, null: false, default: 0
      t.integer :targets_partial, null: false, default: 0
      t.integer :targets_failed, null: false, default: 0
      t.integer :targets_quarantined, null: false, default: 0

      t.integer :resources_observed, null: false, default: 0
      t.integer :resources_reconciled, null: false, default: 0
      t.integer :resources_quarantined, null: false, default: 0

      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end

    add_index :infrastructure_configuration_runs,
              :execution_identifier,
              unique: true,
              name: "idx_ic_runs_execution"

    add_index :infrastructure_configuration_runs,
              :source_digest,
              unique: true,
              name: "idx_ic_runs_digest"

    create_table :infrastructure_configuration_observations do |t|
      t.references :infrastructure_configuration_run,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_ic_obs_run" }

      t.references :infrastructure_asset,
                   foreign_key: true,
                   index: { name: "idx_ic_obs_asset" }

      t.string :target_hostname, null: false
      t.string :reported_fqdn
      t.string :status, null: false
      t.string :identity_status, null: false
      t.datetime :observed_at, null: false

      t.jsonb :resources, null: false, default: []
      t.jsonb :component_checks, null: false, default: []
      t.jsonb :diagnostics, null: false, default: []

      t.timestamps
    end

    add_index :infrastructure_configuration_observations,
              [ :infrastructure_configuration_run_id, :target_hostname ],
              unique: true,
              name: "idx_ic_obs_run_target"

    create_table :infrastructure_configuration_resources do |t|
      t.references :infrastructure_asset,
                   null: false,
                   foreign_key: true,
                   index: { name: "idx_ic_res_asset" }

      t.references :last_discovery_run,
                   null: false,
                   foreign_key: {
                     to_table: :infrastructure_configuration_runs
                   },
                   index: { name: "idx_ic_res_last_run" }

      t.string :resource_type, null: false
      t.string :external_id, null: false
      t.string :name, null: false

      t.jsonb :properties, null: false, default: {}

      t.datetime :first_observed_at, null: false
      t.datetime :last_observed_at, null: false

      t.timestamps
    end

    add_index :infrastructure_configuration_resources,
              [ :infrastructure_asset_id, :resource_type, :external_id ],
              unique: true,
              name: "idx_ic_res_identity"

    add_index :infrastructure_configuration_resources,
              :resource_type,
              name: "idx_ic_res_type"
  end
end
