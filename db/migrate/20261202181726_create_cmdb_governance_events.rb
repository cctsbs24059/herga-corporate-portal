class CreateCmdbGovernanceEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :cmdb_governance_events do |t|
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

    add_index :cmdb_governance_events,
              [ :subject_type, :subject_id ],
              name: "idx_cmdb_governance_subject"

    add_index :cmdb_governance_events, :occurred_at
    add_index :cmdb_governance_events, :action

    add_check_constraint :cmdb_governance_events,
                         "subject_id > 0",
                         name: "chk_cmdb_governance_subject_id"

    add_check_constraint :cmdb_governance_events,
                         "subject_type IN ('CmdbConfigurationItem', 'CmdbBusinessService', 'CmdbServiceDependency')",
                         name: "chk_cmdb_governance_subject_type"
  end
end
