class CreateEnterpriseGrcControls < ActiveRecord::Migration[8.1]
  def change
    create_table :grc_controls do |t|
      t.string :control_number, null: false
      t.string :name, null: false
      t.text :description, null: false
      t.text :objective, null: false

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.string :control_nature, null: false
      t.string :execution_method, null: false
      t.string :frequency, null: false
      t.string :status, null: false, default: "Draft"

      t.boolean :key_control, null: false, default: false

      t.text :execution_procedure, null: false
      t.text :evidence_requirements, null: false

      t.datetime :approved_at
      t.datetime :next_review_at
      t.datetime :retired_at

      t.timestamps
    end

    add_index :grc_controls, :control_number, unique: true
    add_index :grc_controls, :status
    add_index :grc_controls, :next_review_at

    add_check_constraint :grc_controls,
      "control_nature IN ('Preventive','Detective','Corrective')",
      name: "grc_control_nature_valid"

    add_check_constraint :grc_controls,
      "execution_method IN ('Manual','Automated','Hybrid')",
      name: "grc_control_execution_valid"

    add_check_constraint :grc_controls,
      "frequency IN ('Continuous','Daily','Weekly','Monthly','Quarterly','Annually','EventDriven')",
      name: "grc_control_frequency_valid"

    add_check_constraint :grc_controls,
      "status IN ('Draft','Active','Suspended','Retired')",
      name: "grc_control_status_valid"

    add_check_constraint :grc_controls,
      "status <> 'Active' OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND next_review_at IS NOT NULL)",
      name: "grc_control_activation_evidence"

    add_check_constraint :grc_controls,
      "approved_by_id IS NULL OR (approved_by_id <> owner_id AND approved_by_id <> registered_by_id)",
      name: "grc_control_independent_approval"

    add_check_constraint :grc_controls,
      "status <> 'Retired' OR retired_at IS NOT NULL",
      name: "grc_control_retirement_evidence"

    create_table :grc_risk_controls do |t|
      t.references :grc_risk, null: false, foreign_key: true
      t.references :grc_control, null: false, foreign_key: true

      t.references :mapped_by, null: false,
        foreign_key: { to_table: :users }

      t.string :coverage, null: false
      t.string :status, null: false, default: "Proposed"
      t.text :rationale, null: false

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.datetime :approved_at

      t.timestamps
    end

    add_index :grc_risk_controls,
      [ :grc_risk_id, :grc_control_id ],
      unique: true,
      name: "idx_grc_unique_risk_control"

    add_check_constraint :grc_risk_controls,
      "coverage IN ('Primary','Supporting','Compensating')",
      name: "grc_control_coverage_valid"

    add_check_constraint :grc_risk_controls,
      "status IN ('Proposed','Approved','Withdrawn')",
      name: "grc_control_mapping_status_valid"

    add_check_constraint :grc_risk_controls,
      "status <> 'Approved' OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> mapped_by_id)",
      name: "grc_control_mapping_approval"

    create_table :grc_control_assessments do |t|
      t.references :grc_control, null: false, foreign_key: true

      t.references :assessed_by, null: false,
        foreign_key: { to_table: :users }

      t.string :design_adequacy, null: false
      t.string :implementation_status, null: false
      t.text :rationale, null: false
      t.text :evidence, null: false
      t.text :limitations, null: false
      t.datetime :assessed_at, null: false

      t.jsonb :control_snapshot, null: false, default: {}

      t.timestamps
    end

    add_index :grc_control_assessments,
      [ :grc_control_id, :assessed_at ],
      name: "idx_grc_control_assessment_history"

    add_check_constraint :grc_control_assessments,
      "design_adequacy IN ('Adequate','PartiallyAdequate','Inadequate','NotAssessed')",
      name: "grc_control_design_valid"

    add_check_constraint :grc_control_assessments,
      "implementation_status IN ('Implemented','PartiallyImplemented','NotImplemented','NotVerified')",
      name: "grc_control_implementation_valid"

    create_table :grc_control_events do |t|
      t.references :grc_control, null: false, foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.datetime :occurred_at, null: false

      t.timestamps
    end

    add_index :grc_control_events,
      [ :grc_control_id, :occurred_at ],
      name: "idx_grc_control_event_history"
  end
end
