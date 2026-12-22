class CreateEnterpriseCmdbFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :cmdb_ci_types do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :category, null: false
      t.text :description
      t.boolean :active, null: false, default: true
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_ci_types, :code, unique: true
    add_index :cmdb_ci_types, [ :category, :active ]

    create_table :cmdb_configuration_items do |t|
      t.references :cmdb_ci_type,
                   null: false,
                   foreign_key: true

      t.string :ci_identifier, null: false
      t.string :name, null: false
      t.string :canonical_key, null: false
      t.string :status, null: false, default: "Active"
      t.string :environment, null: false, default: "Unknown"
      t.string :criticality, null: false, default: "Unknown"
      t.string :management_source, null: false, default: "Manual"

      t.string :fqdn
      t.string :location
      t.string :owner
      t.string :support_group
      t.text :description

      t.datetime :first_discovered_at
      t.datetime :last_discovered_at
      t.datetime :retired_at

      t.jsonb :properties, null: false, default: {}
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end

    add_index :cmdb_configuration_items,
              :ci_identifier,
              unique: true

    add_index :cmdb_configuration_items,
              :canonical_key,
              unique: true

    add_index :cmdb_configuration_items, :name
    add_index :cmdb_configuration_items, :fqdn
    add_index :cmdb_configuration_items, :status
    add_index :cmdb_configuration_items, :criticality

    add_check_constraint :cmdb_configuration_items,
      "status IN ('Planned','Active','Inactive','Retired','Unknown')",
      name: "cmdb_ci_valid_status"

    create_table :cmdb_reconciliation_runs do |t|
      t.string :execution_identifier, null: false
      t.string :source_system, null: false
      t.string :status, null: false, default: "Pending"
      t.string :trigger_type, null: false, default: "Manual"

      t.references :initiated_by,
                   foreign_key: { to_table: :users }

      t.datetime :started_at
      t.datetime :completed_at

      t.integer :records_examined, null: false, default: 0
      t.integer :records_created, null: false, default: 0
      t.integer :records_updated, null: false, default: 0
      t.integer :records_unchanged, null: false, default: 0
      t.integer :records_skipped, null: false, default: 0
      t.integer :records_failed, null: false, default: 0

      t.text :summary
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_reconciliation_runs,
              :execution_identifier,
              unique: true

    add_index :cmdb_reconciliation_runs,
              [ :source_system, :status ]

    add_check_constraint :cmdb_reconciliation_runs,
      "status IN ('Pending','Running','Successful','Partial','Failed','Cancelled')",
      name: "cmdb_run_valid_status"

    add_check_constraint :cmdb_reconciliation_runs,
      "records_examined >= 0 AND records_created >= 0 AND " \
      "records_updated >= 0 AND records_unchanged >= 0 AND " \
      "records_skipped >= 0 AND records_failed >= 0",
      name: "cmdb_run_nonnegative_counters"

    create_table :cmdb_source_references do |t|
      t.references :cmdb_configuration_item,
                   null: false,
                   foreign_key: true

      t.string :source_system, null: false
      t.string :source_record_type, null: false
      t.bigint :source_record_id, null: false
      t.string :external_identifier

      t.string :status, null: false, default: "Active"
      t.datetime :first_seen_at, null: false
      t.datetime :last_seen_at, null: false

      t.references :last_reconciliation_run,
                   foreign_key: {
                     to_table: :cmdb_reconciliation_runs
                   }

      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_source_references,
              [ :source_system, :source_record_type, :source_record_id ],
              unique: true,
              name: "idx_cmdb_source_identity"

    add_check_constraint :cmdb_source_references,
      "source_record_id > 0",
      name: "cmdb_source_positive_id"

    create_table :cmdb_relationship_types do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :inverse_name, null: false
      t.text :description
      t.boolean :active, null: false, default: true
      t.boolean :directional, null: false, default: true
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_relationship_types, :code, unique: true

    create_table :cmdb_relationships do |t|
      t.references :cmdb_relationship_type,
                   null: false,
                   foreign_key: true

      t.references :source_ci,
                   null: false,
                   foreign_key: {
                     to_table: :cmdb_configuration_items
                   }

      t.references :target_ci,
                   null: false,
                   foreign_key: {
                     to_table: :cmdb_configuration_items
                   }

      t.string :status, null: false, default: "Active"
      t.string :source_system, null: false, default: "Manual"
      t.datetime :first_observed_at
      t.datetime :last_observed_at
      t.text :description
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_relationships,
              [ :source_ci_id, :target_ci_id, :cmdb_relationship_type_id ],
              unique: true,
              name: "idx_cmdb_relationship_identity"

    add_check_constraint :cmdb_relationships,
      "source_ci_id <> target_ci_id",
      name: "cmdb_relationship_no_self_reference"

    create_table :cmdb_business_services do |t|
      t.string :service_identifier, null: false
      t.string :name, null: false
      t.string :status, null: false, default: "Active"
      t.string :criticality, null: false, default: "Unknown"
      t.string :business_owner
      t.string :technical_owner
      t.string :support_group
      t.text :description
      t.integer :recovery_time_minutes
      t.integer :recovery_point_minutes
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_business_services,
              :service_identifier,
              unique: true

    add_check_constraint :cmdb_business_services,
      "(recovery_time_minutes IS NULL OR recovery_time_minutes >= 0) AND " \
      "(recovery_point_minutes IS NULL OR recovery_point_minutes >= 0)",
      name: "cmdb_service_valid_recovery_objectives"

    create_table :cmdb_service_dependencies do |t|
      t.references :cmdb_business_service,
                   null: false,
                   foreign_key: true

      t.references :cmdb_configuration_item,
                   null: false,
                   foreign_key: true

      t.string :dependency_type, null: false, default: "Required"
      t.string :status, null: false, default: "Active"
      t.text :description
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_service_dependencies,
              [ :cmdb_business_service_id, :cmdb_configuration_item_id ],
              unique: true,
              name: "idx_cmdb_service_dependency_identity"

    create_table :cmdb_lifecycle_events do |t|
      t.references :cmdb_configuration_item,
                   null: false,
                   foreign_key: true

      t.references :actor,
                   foreign_key: { to_table: :users }

      t.string :event_type, null: false
      t.string :previous_status
      t.string :new_status
      t.datetime :occurred_at, null: false
      t.text :description
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_lifecycle_events,
              [ :cmdb_configuration_item_id, :occurred_at ],
              name: "idx_cmdb_lifecycle_chronology"

    create_table :cmdb_reconciliation_events do |t|
      t.references :cmdb_reconciliation_run,
                   null: false,
                   foreign_key: true

      t.references :cmdb_configuration_item,
                   foreign_key: true

      t.string :severity, null: false, default: "Information"
      t.string :event_type, null: false
      t.string :source_record_type
      t.bigint :source_record_id
      t.text :message, null: false
      t.datetime :occurred_at, null: false
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end

    add_index :cmdb_reconciliation_events,
              [ :cmdb_reconciliation_run_id, :occurred_at ],
              name: "idx_cmdb_reconciliation_chronology"
  end
end
