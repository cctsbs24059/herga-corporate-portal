class CreateItsmAdministrationEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :itsm_administration_events do |t|
      t.references :actor,
                   null: false,
                   foreign_key: { to_table: :users }

      t.string :subject_type, null: false
      t.bigint :subject_id, null: false
      t.string :action, null: false
      t.text :rationale, null: false

      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}

      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :itsm_administration_events,
              [ :subject_type, :subject_id ],
              name: "idx_itsm_admin_subject"

    add_index :itsm_administration_events, :occurred_at

    add_check_constraint :itsm_administration_events,
                         "subject_id > 0",
                         name: "chk_itsm_admin_subject_id"

    add_check_constraint :itsm_administration_events,
                         "subject_type IN ('ItsmAssignmentGroup', 'ItsmGroupMembership', 'ItsmSlaPolicy')",
                         name: "chk_itsm_admin_subject_type"

    add_index :itsm_sla_policies,
              [ :ticket_type, :priority ],
              unique: true,
              where: "active = TRUE",
              name: "idx_itsm_unique_active_sla"
  end
end
