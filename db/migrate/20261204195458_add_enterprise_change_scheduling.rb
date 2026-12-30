class AddEnterpriseChangeScheduling < ActiveRecord::Migration[8.1]
  def up
    create_table :change_maintenance_windows do |t|
      t.string :name, null: false
      t.string :window_type, null: false
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.text :rationale, null: false
      t.references :configured_by, null: false,
        foreign_key: { to_table: :users }
      t.timestamps
    end

    add_index :change_maintenance_windows,
      [ :window_type, :starts_at, :ends_at ],
      name: "idx_change_window_period"

    add_check_constraint :change_maintenance_windows,
      "window_type IN ('Maintenance', 'Blackout')",
      name: "chk_change_window_type"

    add_check_constraint :change_maintenance_windows,
      "ends_at > starts_at",
      name: "chk_change_window_period"

    add_reference :change_requests,
      :change_maintenance_window,
      foreign_key: true

    create_table :change_implementation_records do |t|
      t.references :change_request, null: false,
        foreign_key: true
      t.references :actor, null: false,
        foreign_key: { to_table: :users }
      t.string :operation, null: false
      t.text :evidence, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_check_constraint :change_implementation_records,
      "operation IN ('Scheduled', 'Rescheduled', 'Started', 'Completed', 'Failed', 'RolledBack', 'RollbackFailed', 'Unscheduled')",
      name: "chk_change_implementation_operation"

    add_index :change_implementation_records,
      [ :change_request_id, :occurred_at ],
      name: "idx_change_implementation_history"

    remove_check_constraint :change_requests,
      name: "chk_change_request_status"

    add_check_constraint :change_requests,
      "status IN ('Draft', 'Submitted', 'UnderReview', 'Authorised', 'Rejected', 'Cancelled', 'Scheduled', 'Implementing', 'Implemented', 'Failed', 'RolledBack')",
      name: "chk_change_request_status"

    remove_check_constraint :change_requests,
      name: "chk_change_approval_evidence"

    add_check_constraint :change_requests,
      "status NOT IN ('Authorised', 'Scheduled', 'Implementing', 'Implemented', 'Failed', 'RolledBack') OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL)",
      name: "chk_change_approval_evidence"

    add_check_constraint :change_requests,
      "status NOT IN ('Scheduled', 'Implementing', 'Implemented', 'Failed', 'RolledBack') OR (planned_start_at IS NOT NULL AND planned_end_at IS NOT NULL AND change_maintenance_window_id IS NOT NULL)",
      name: "chk_change_schedule_evidence"
  end

  def down
    if select_value(
      "SELECT COUNT(*) FROM change_requests WHERE status IN ('Scheduled', 'Implementing', 'Implemented', 'Failed', 'RolledBack')"
    ).to_i.positive? ||
       select_value(
         "SELECT COUNT(*) FROM change_implementation_records"
       ).to_i.positive? ||
       select_value(
         "SELECT COUNT(*) FROM change_maintenance_windows"
       ).to_i.positive?
      raise ActiveRecord::IrreversibleMigration,
        "Scheduling or implementation evidence exists"
    end

    remove_check_constraint :change_requests,
      name: "chk_change_schedule_evidence"

    remove_check_constraint :change_requests,
      name: "chk_change_approval_evidence"

    add_check_constraint :change_requests,
      "status <> 'Authorised' OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL)",
      name: "chk_change_approval_evidence"

    remove_check_constraint :change_requests,
      name: "chk_change_request_status"

    add_check_constraint :change_requests,
      "status IN ('Draft', 'Submitted', 'UnderReview', 'Authorised', 'Rejected', 'Cancelled')",
      name: "chk_change_request_status"

    drop_table :change_implementation_records

    remove_reference :change_requests,
      :change_maintenance_window,
      foreign_key: true

    drop_table :change_maintenance_windows
  end
end
