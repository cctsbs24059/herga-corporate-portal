class CreateEnterpriseGrcAssurance < ActiveRecord::Migration[8.1]
  def change
    create_table :grc_control_test_plans do |t|
      t.references :grc_control, null: false, foreign_key: true
      t.references :tester, null: false,
        foreign_key: { to_table: :users }
      t.references :created_by, null: false,
        foreign_key: { to_table: :users }
      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.string :name, null: false
      t.string :frequency, null: false
      t.string :status, null: false, default: "Draft"
      t.text :objective, null: false
      t.text :procedure, null: false
      t.text :sampling_method, null: false
      t.text :success_criteria, null: false
      t.datetime :next_test_at, null: false
      t.datetime :approved_at

      t.timestamps
    end

    add_index :grc_control_test_plans, [ :status, :next_test_at ]

    add_check_constraint :grc_control_test_plans,
      "status IN ('Draft','Approved','Retired')",
      name: "grc_test_plan_status"

    add_check_constraint :grc_control_test_plans,
      "frequency IN ('Monthly','Quarterly','SemiAnnual','Annually','EventDriven')",
      name: "grc_test_plan_frequency"

    add_check_constraint :grc_control_test_plans,
      "status <> 'Approved' OR (approved_by_id IS NOT NULL AND approved_at IS NOT NULL AND approved_by_id <> created_by_id AND approved_by_id <> tester_id)",
      name: "grc_test_plan_approval"

    create_table :grc_control_tests do |t|
      t.references :grc_control_test_plan,
        null: false, foreign_key: true

      t.references :performed_by, null: false,
        foreign_key: { to_table: :users }

      t.string :test_number, null: false
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.integer :population_size, null: false
      t.integer :sample_size, null: false
      t.integer :exception_count, null: false
      t.string :result, null: false
      t.text :evidence, null: false
      t.text :conclusion, null: false
      t.text :limitations, null: false
      t.datetime :performed_at, null: false
      t.jsonb :plan_snapshot, null: false, default: {}

      t.timestamps
    end

    add_index :grc_control_tests, :test_number, unique: true

    add_check_constraint :grc_control_tests,
      "period_end >= period_start",
      name: "grc_test_period_valid"

    add_check_constraint :grc_control_tests,
      "population_size >= sample_size AND sample_size > 0 AND exception_count >= 0 AND exception_count <= sample_size",
      name: "grc_test_sample_valid"

    add_check_constraint :grc_control_tests,
      "result IN ('Effective','PartiallyEffective','Ineffective','Inconclusive')",
      name: "grc_test_result_valid"

    add_check_constraint :grc_control_tests,
      "result <> 'Effective' OR exception_count = 0",
      name: "grc_effective_test_exceptions"

    create_table :grc_assurance_reviews do |t|
      t.references :grc_control_test,
        null: false, foreign_key: true,
        index: { unique: true }

      t.references :reviewed_by, null: false,
        foreign_key: { to_table: :users }

      t.string :decision, null: false
      t.text :rationale, null: false
      t.datetime :reviewed_at, null: false

      t.timestamps
    end

    add_check_constraint :grc_assurance_reviews,
      "decision IN ('Approved','Rejected')",
      name: "grc_assurance_decision"

    create_table :grc_findings do |t|
      t.references :grc_control, null: false, foreign_key: true
      t.references :grc_control_test,
        null: false, foreign_key: true,
        index: { unique: true }

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.references :raised_by, null: false,
        foreign_key: { to_table: :users }

      t.references :closed_by,
        foreign_key: { to_table: :users }

      t.references :retest,
        foreign_key: { to_table: :grc_control_tests }

      t.string :finding_number, null: false
      t.string :title, null: false
      t.string :severity, null: false
      t.string :status, null: false, default: "Open"
      t.text :description, null: false
      t.text :root_cause
      t.text :closure_rationale
      t.datetime :due_at, null: false
      t.datetime :closed_at

      t.timestamps
    end

    add_index :grc_findings, :finding_number, unique: true
    add_index :grc_findings, [ :status, :due_at ]

    add_check_constraint :grc_findings,
      "severity IN ('Low','Medium','High','Critical')",
      name: "grc_finding_severity"

    add_check_constraint :grc_findings,
      "status IN ('Open','Remediation','PendingRetest','Closed')",
      name: "grc_finding_status"

    add_check_constraint :grc_findings,
      "status <> 'Closed' OR (closed_by_id IS NOT NULL AND closed_at IS NOT NULL AND retest_id IS NOT NULL AND closure_rationale IS NOT NULL AND closed_by_id <> owner_id)",
      name: "grc_finding_closure_evidence"

    create_table :grc_remediation_actions do |t|
      t.references :grc_finding, null: false, foreign_key: true
      t.references :assigned_to, null: false,
        foreign_key: { to_table: :users }
      t.references :created_by, null: false,
        foreign_key: { to_table: :users }

      t.text :description, null: false
      t.text :success_criteria, null: false
      t.string :status, null: false, default: "Open"
      t.datetime :due_at, null: false
      t.text :completion_evidence
      t.datetime :completed_at

      t.timestamps
    end

    add_index :grc_remediation_actions, [ :status, :due_at ]

    add_check_constraint :grc_remediation_actions,
      "status IN ('Open','Completed')",
      name: "grc_remediation_status"

    add_check_constraint :grc_remediation_actions,
      "status <> 'Completed' OR (completed_at IS NOT NULL AND completion_evidence IS NOT NULL)",
      name: "grc_remediation_completion"

    create_table :grc_assurance_events do |t|
      t.references :grc_control, null: false, foreign_key: true
      t.references :grc_finding, foreign_key: true
      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.datetime :occurred_at, null: false

      t.timestamps
    end
  end
end
