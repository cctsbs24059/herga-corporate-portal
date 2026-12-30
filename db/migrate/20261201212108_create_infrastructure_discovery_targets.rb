class CreateInfrastructureDiscoveryTargets < ActiveRecord::Migration[8.1]
  def change
    create_table :infrastructure_discovery_targets do |t|
      t.references :infrastructure_asset,
                   null: true,
                   foreign_key: true

      t.string :hostname, null: false
      t.string :protocol, null: false
      t.integer :port, null: false
      t.string :target_type, null: false

      t.string :status,
               null: false,
               default: "Active"

      t.boolean :discovery_enabled,
                null: false,
                default: false

      t.string :credential_reference
      t.string :expected_machine_identity

      t.datetime :last_discovered_at

      t.jsonb :metadata,
              null: false,
              default: {}

      t.timestamps
    end

    add_index :infrastructure_discovery_targets,
              [ :hostname, :protocol, :port ],
              unique: true,
              name: "idx_infrastructure_discovery_target_identity"

    add_index :infrastructure_discovery_targets,
              [ :status, :discovery_enabled ],
              name: "idx_infrastructure_discovery_target_readiness"

    add_check_constraint :infrastructure_discovery_targets,
                         "port BETWEEN 1 AND 65535",
                         name: "chk_discovery_target_port"
  end
end
