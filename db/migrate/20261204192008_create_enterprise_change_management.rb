class CreateEnterpriseChangeManagement < ActiveRecord::Migration[8.1]
  def change
    create_table :change_requests do |t|
      t.string :change_number, null: false
      t.string :title, null: false, limit: 200
      t.text :description, null: false
      t.string :change_type, null: false, default: "Normal"
      t.string :status, null: false, default: "Draft"
      t.string :risk_level, null: false, default: "Unassessed"

      t.references :requested_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.references :cmdb_business_service, foreign_key: true

      t.datetime :submitted_at
      t.datetime :approved_at
      t.datetime :planned_start_at
      t.datetime :planned_end_at

      t.timestamps
    end

    add_index :change_requests, :change_number, unique: true
    add_index :change_requests, [ :status, :change_type ]

    add_check_constraint :change_requests,
      "change_type IN ('Standard','Normal','Emergency')",
      name: "chk_change_request_type"

    add_check_constraint :change_requests,
      "status IN ('Draft','Submitted','UnderReview','Authorised','Rejected','Cancelled')",
      name: "chk_change_request_status"

    add_check_constraint :change_requests,
      "risk_level IN ('Unassessed','Low','Medium','High','Critical')",
      name: "chk_change_request_risk"

    add_check_constraint :change_requests,
      "approved_by_id IS NULL OR approved_by_id <> requested_by_id",
      name: "chk_change_independent_approval"

    add_check_constraint :change_requests,
      "status <> 'Authorised' OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL)",
      name: "chk_change_approval_evidence"

    add_check_constraint :change_requests,
      "planned_end_at IS NULL OR (planned_start_at IS NOT NULL AND planned_end_at > planned_start_at)",
      name: "chk_change_planned_window"

    create_table :change_plans do |t|
      t.references :change_request, null: false,
        foreign_key: true, index: { unique: true }

      t.text :implementation_plan, null: false
      t.text :test_plan, null: false
      t.text :rollback_plan, null: false
      t.text :success_criteria, null: false
      t.timestamps
    end

    create_table :change_configuration_items do |t|
      t.references :change_request, null: false, foreign_key: true
      t.references :cmdb_configuration_item, null: false,
        foreign_key: true
      t.text :description, null: false
      t.timestamps
    end

    add_index :change_configuration_items,
      [ :change_request_id, :cmdb_configuration_item_id ],
      unique: true, name: "idx_change_unique_ci"

    create_table :change_ticket_links do |t|
      t.references :change_request, null: false, foreign_key: true
      t.references :itsm_ticket, null: false, foreign_key: true
      t.text :description, null: false
      t.timestamps
    end

    add_index :change_ticket_links,
      [ :change_request_id, :itsm_ticket_id ],
      unique: true, name: "idx_change_unique_ticket"

    create_table :change_events do |t|
      t.references :change_request, null: false, foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :change_events, [ :change_request_id, :occurred_at ]
  end
end
