# frozen_string_literal: true

class CreateDirectoryDiscoveryHistory < ActiveRecord::Migration[8.1]
  def change
    # ========================================================
    # DIRECTORY DISCOVERY EXECUTION HISTORY
    # ========================================================

    create_table :directory_discovery_runs do |t|
      t.references :directory_forest,
                   null: false,
                   foreign_key: true

      t.references :directory_domain,
                   null: true,
                   foreign_key: true

      t.references :initiated_by,
                   null: true,
                   foreign_key: {
                     to_table: :users
                   }

      t.string :execution_token,
               null: false,
               limit: 36

      t.string :discovery_type,
               null: false,
               default: "Full"

      t.string :trigger_type,
               null: false,
               default: "Manual"

      t.string :status,
               null: false,
               default: "Pending"

      t.string :active_job_id

      t.datetime :started_at
      t.datetime :completed_at
      t.datetime :heartbeat_at

      # ======================================================
      # DISCOVERY COUNTERS
      # ======================================================

      t.integer :forests_discovered,
                null: false,
                default: 0

      t.integer :domains_discovered,
                null: false,
                default: 0

      t.integer :domain_controllers_discovered,
                null: false,
                default: 0

      t.integer :sites_discovered,
                null: false,
                default: 0

      t.integer :trusts_discovered,
                null: false,
                default: 0

      t.integer :subnets_discovered,
                null: false,
                default: 0

      t.integer :objects_created,
                null: false,
                default: 0

      t.integer :objects_updated,
                null: false,
                default: 0

      t.integer :objects_unchanged,
                null: false,
                default: 0

      t.integer :objects_failed,
                null: false,
                default: 0

      t.integer :warning_count,
                null: false,
                default: 0

      t.integer :error_count,
                null: false,
                default: 0

      t.text :summary
      t.text :error_message
      t.text :cancellation_reason

      t.jsonb :metadata,
              null: false,
              default: {}

      t.timestamps
    end

    add_index :directory_discovery_runs,
              :execution_token,
              unique: true

    add_index :directory_discovery_runs,
              :status

    add_index :directory_discovery_runs,
              :discovery_type

    add_index :directory_discovery_runs,
              :trigger_type

    add_index :directory_discovery_runs,
              :started_at

    add_index :directory_discovery_runs,
              :completed_at

    add_index :directory_discovery_runs,
              :heartbeat_at

    add_index :directory_discovery_runs,
              :active_job_id

    add_index :directory_discovery_runs,
              [ :directory_forest_id, :created_at ],
              name: "idx_directory_runs_forest_history"

    # Prevent overlapping discovery executions
    # within the same forest.

    add_index :directory_discovery_runs,
              :directory_forest_id,
              unique: true,
              where: "status IN ('Pending', 'Running')",
              name: "idx_directory_runs_one_active"

    add_check_constraint :directory_discovery_runs,
                         "status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed', 'Cancelled')",
                         name: "chk_directory_runs_status"

    add_check_constraint :directory_discovery_runs,
                         "discovery_type IN ('Full', 'Forest', 'Domains', 'Domain Controllers', 'Sites', 'Trusts', 'Subnets', 'Infrastructure')",
                         name: "chk_directory_runs_type"

    add_check_constraint :directory_discovery_runs,
                         "trigger_type IN ('Manual', 'Scheduled', 'System')",
                         name: "chk_directory_runs_trigger"

    add_check_constraint :directory_discovery_runs,
                         "completed_at IS NULL OR started_at IS NULL OR completed_at >= started_at",
                         name: "chk_directory_runs_timestamps"

    add_check_constraint :directory_discovery_runs,
                         <<~SQL.squish,
                           (
                             status = 'Pending'
                             AND started_at IS NULL
                             AND completed_at IS NULL
                           )
                           OR
                           (
                             status = 'Running'
                             AND started_at IS NOT NULL
                             AND completed_at IS NULL
                           )
                           OR
                           (
                             status IN ('Successful', 'Partial', 'Failed')
                             AND started_at IS NOT NULL
                             AND completed_at IS NOT NULL
                           )
                           OR
                           (
                             status = 'Cancelled'
                             AND completed_at IS NOT NULL
                           )
                         SQL
                         name: "chk_directory_runs_lifecycle"

    counters = %w[
      forests_discovered
      domains_discovered
      domain_controllers_discovered
      sites_discovered
      trusts_discovered
      subnets_discovered
      objects_created
      objects_updated
      objects_unchanged
      objects_failed
      warning_count
      error_count
    ]

    add_check_constraint :directory_discovery_runs,
                         counters.map { |column| "#{column} >= 0" }.join(" AND "),
                         name: "chk_directory_runs_counters"

    # ========================================================
    # DIRECTORY DISCOVERY EVENTS
    # ========================================================

    create_table :directory_discovery_events do |t|
      t.references :directory_discovery_run,
                   null: false,
                   foreign_key: true

      t.references :directory_domain,
                   null: true,
                   foreign_key: true

      t.string :severity,
               null: false,
               default: "Information"

      t.string :event_type,
               null: false

      t.string :object_type
      t.string :object_identifier

      t.text :message,
             null: false

      t.jsonb :details,
              null: false,
              default: {}

      t.datetime :occurred_at,
                 null: false

      t.timestamps
    end

    add_index :directory_discovery_events,
              :severity

    add_index :directory_discovery_events,
              :event_type

    add_index :directory_discovery_events,
              :occurred_at

    add_index :directory_discovery_events,
              [ :directory_discovery_run_id, :occurred_at ],
              name: "idx_directory_events_run_history"

    add_check_constraint :directory_discovery_events,
                         "severity IN ('Information', 'Success', 'Warning', 'Error')",
                         name: "chk_directory_events_severity"

    add_check_constraint :directory_discovery_events,
                         "event_type IN ('Lifecycle', 'Connection', 'Discovery', 'Creation', 'Update', 'Unchanged', 'Validation', 'Failure', 'Cancellation')",
                         name: "chk_directory_events_type"
  end
end
