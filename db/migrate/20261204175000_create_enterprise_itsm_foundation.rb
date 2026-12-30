class CreateEnterpriseItsmFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :itsm_categories do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :ticket_type, null: false
      t.references :parent, foreign_key: { to_table: :itsm_categories }
      t.text :description
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :itsm_categories, :code, unique: true

    create_table :itsm_assignment_groups do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description
      t.references :manager, foreign_key: { to_table: :users }
      t.boolean :active, null: false, default: false
      t.timestamps
    end
    add_index :itsm_assignment_groups, :code, unique: true

    create_table :itsm_group_memberships do |t|
      t.references :itsm_assignment_group, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :membership_role, null: false, default: "Member"
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :itsm_group_memberships,
              [ :itsm_assignment_group_id, :user_id ],
              unique: true, name: "idx_itsm_group_member"

    create_table :itsm_service_catalogue_items do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description, null: false
      t.string :status, null: false, default: "Draft"
      t.boolean :approval_required, null: false, default: true
      t.references :cmdb_business_service, foreign_key: true
      t.references :itsm_assignment_group, foreign_key: true
      t.jsonb :request_schema, null: false, default: {}
      t.timestamps
    end
    add_index :itsm_service_catalogue_items, :code, unique: true

    create_table :itsm_tickets do |t|
      t.string :ticket_number, null: false
      t.string :ticket_type, null: false
      t.string :short_description, null: false, limit: 200
      t.text :description, null: false
      t.string :status, null: false, default: "New"
      t.string :impact, null: false, default: "Medium"
      t.string :urgency, null: false, default: "Medium"
      t.string :priority, null: false, default: "P3"
      t.references :requested_by, null: false,
                   foreign_key: { to_table: :users }
      t.references :opened_by, null: false,
                   foreign_key: { to_table: :users }
      t.references :assigned_to, foreign_key: { to_table: :users }
      t.references :itsm_category, foreign_key: true
      t.references :itsm_assignment_group, foreign_key: true
      t.references :cmdb_business_service, foreign_key: true
      t.datetime :opened_at, null: false
      t.datetime :first_response_at
      t.datetime :resolved_at
      t.datetime :closed_at
      t.text :resolution_summary
      t.integer :lock_version, null: false, default: 0
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :itsm_tickets, :ticket_number, unique: true
    add_index :itsm_tickets, [ :ticket_type, :status ]
    add_index :itsm_tickets, [ :status, :priority ]
    add_index :itsm_tickets, :opened_at

    create_table :itsm_incidents do |t|
      t.references :itsm_ticket, null: false, foreign_key: true,
                   index: { unique: true }
      t.datetime :detected_at
      t.datetime :service_restored_at
      t.boolean :major_incident, null: false, default: false
      t.text :symptoms
      t.text :workaround
      t.timestamps
    end

    create_table :itsm_service_requests do |t|
      t.references :itsm_ticket, null: false, foreign_key: true,
                   index: { unique: true }
      t.references :itsm_service_catalogue_item, foreign_key: true
      t.string :approval_status, null: false, default: "NotRequested"
      t.jsonb :request_parameters, null: false, default: {}
      t.text :fulfilment_summary
      t.datetime :fulfilled_at
      t.timestamps
    end

    create_table :itsm_problems do |t|
      t.references :itsm_ticket, null: false, foreign_key: true,
                   index: { unique: true }
      t.text :root_cause
      t.text :workaround
      t.text :permanent_resolution
      t.datetime :root_cause_identified_at
      t.timestamps
    end

    create_table :itsm_known_errors do |t|
      t.references :itsm_problem, null: false, foreign_key: true
      t.string :title, null: false
      t.text :description, null: false
      t.text :workaround, null: false
      t.string :status, null: false, default: "Draft"
      t.references :published_by, foreign_key: { to_table: :users }
      t.datetime :published_at
      t.timestamps
    end

    create_table :itsm_ticket_assignments do |t|
      t.references :itsm_ticket, null: false, foreign_key: true
      t.references :itsm_assignment_group, null: false, foreign_key: true
      t.references :assigned_to, foreign_key: { to_table: :users }
      t.references :assigned_by, null: false,
                   foreign_key: { to_table: :users }
      t.datetime :assigned_at, null: false
      t.datetime :ended_at
      t.text :reason, null: false
      t.timestamps
    end

    add_index :itsm_ticket_assignments, :itsm_ticket_id,
              unique: true, where: "ended_at IS NULL",
              name: "idx_itsm_current_assignment"

    create_table :itsm_ticket_comments do |t|
      t.references :itsm_ticket, null: false, foreign_key: true
      t.references :author, null: false,
                   foreign_key: { to_table: :users }
      t.text :body, null: false
      t.string :visibility, null: false, default: "Internal"
      t.timestamps
    end

    create_table :itsm_ticket_events do |t|
      t.references :itsm_ticket, null: false, foreign_key: true
      t.references :actor, null: false,
                   foreign_key: { to_table: :users }
      t.string :event_type, null: false
      t.text :description, null: false
      t.datetime :occurred_at, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.timestamps
    end
    add_index :itsm_ticket_events, :occurred_at

    create_table :itsm_ticket_cis do |t|
      t.references :itsm_ticket, null: false, foreign_key: true
      t.references :cmdb_configuration_item, null: false, foreign_key: true
      t.string :relationship_type, null: false, default: "Related"
      t.text :description
      t.timestamps
    end
    add_index :itsm_ticket_cis,
              [ :itsm_ticket_id, :cmdb_configuration_item_id ],
              unique: true, name: "idx_itsm_ticket_ci"

    create_table :itsm_ticket_relationships do |t|
      t.references :source_ticket, null: false,
                   foreign_key: { to_table: :itsm_tickets }
      t.references :target_ticket, null: false,
                   foreign_key: { to_table: :itsm_tickets }
      t.references :created_by, null: false,
                   foreign_key: { to_table: :users }
      t.string :relationship_type, null: false
      t.text :description
      t.timestamps
    end
    add_index :itsm_ticket_relationships,
              [ :source_ticket_id, :target_ticket_id, :relationship_type ],
              unique: true, name: "idx_itsm_ticket_relationship"

    create_table :itsm_sla_policies do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :ticket_type, null: false
      t.string :priority, null: false
      t.integer :response_minutes, null: false
      t.integer :resolution_minutes, null: false
      t.boolean :active, null: false, default: false
      t.timestamps
    end
    add_index :itsm_sla_policies, :code, unique: true

    create_table :itsm_sla_measurements do |t|
      t.references :itsm_ticket, null: false, foreign_key: true
      t.references :itsm_sla_policy, null: false, foreign_key: true
      t.string :metric, null: false
      t.string :status, null: false, default: "Running"
      t.datetime :started_at, null: false
      t.datetime :due_at, null: false
      t.datetime :completed_at
      t.timestamps
    end
    add_index :itsm_sla_measurements,
              [ :itsm_ticket_id, :itsm_sla_policy_id, :metric ],
              unique: true, name: "idx_itsm_sla_measurement"

    add_check_constraint :itsm_tickets,
      "ticket_type IN ('Incident','ServiceRequest','Problem')",
      name: "chk_itsm_ticket_type"

    add_check_constraint :itsm_tickets,
      "status IN ('New','Assigned','InProgress','Pending','Resolved','Closed','Cancelled')",
      name: "chk_itsm_ticket_status"

    add_check_constraint :itsm_tickets,
      "priority IN ('P1','P2','P3','P4','P5')",
      name: "chk_itsm_ticket_priority"

    add_check_constraint :itsm_tickets,
      "impact IN ('High','Medium','Low') AND urgency IN ('High','Medium','Low')",
      name: "chk_itsm_ticket_severity"

    add_check_constraint :itsm_ticket_relationships,
      "source_ticket_id <> target_ticket_id",
      name: "chk_itsm_relationship_not_self"

    add_check_constraint :itsm_sla_policies,
      "response_minutes > 0 AND resolution_minutes >= response_minutes",
      name: "chk_itsm_sla_targets"

    add_check_constraint :itsm_sla_measurements,
      "due_at >= started_at",
      name: "chk_itsm_sla_due"

    add_check_constraint :itsm_ticket_assignments,
      "ended_at IS NULL OR ended_at >= assigned_at",
      name: "chk_itsm_assignment_period"

    add_check_constraint :itsm_ticket_comments,
      "visibility IN ('Public','Internal')",
      name: "chk_itsm_comment_visibility"
  end
end
