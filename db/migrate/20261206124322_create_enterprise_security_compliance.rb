class CreateEnterpriseSecurityCompliance < ActiveRecord::Migration[8.1]
  def change
    create_table :cyber_security_baselines do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.integer :version, null: false
      t.text :description, null: false
      t.string :status, null: false, default: "Draft"

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.datetime :approved_at
      t.text :approval_rationale
      t.timestamps
    end

    add_index :cyber_security_baselines,
      [ :code, :version ], unique: true,
      name: "idx_cyber_baseline_version"

    add_index :cyber_security_baselines, :code,
      unique: true, where: "status = 'Approved'",
      name: "idx_cyber_baseline_active"

    add_check_constraint :cyber_security_baselines,
      "version > 0",
      name: "cyber_baseline_version_positive"

    add_check_constraint :cyber_security_baselines,
      "status IN ('Draft','Approved','Retired')",
      name: "cyber_baseline_status"

    add_check_constraint :cyber_security_baselines,
      "status <> 'Approved' OR " \
      "(approved_by_id IS NOT NULL AND approved_at IS NOT NULL " \
      "AND approved_by_id <> registered_by_id)",
      name: "cyber_baseline_independent_approval"

    create_table :cyber_compliance_rules do |t|
      t.references :cyber_security_baseline, null: false,
        foreign_key: true,
        index: { name: "idx_cyber_rule_baseline" }

      t.string :code, null: false
      t.string :title, null: false
      t.string :resource_type, null: false
      t.string :property_path, null: false
      t.string :operator, null: false
      t.jsonb :expected_value, null: false
      t.string :severity, null: false
      t.text :remediation_guidance, null: false
      t.integer :maximum_age_days, null: false, default: 30
      t.timestamps
    end

    add_index :cyber_compliance_rules,
      [ :cyber_security_baseline_id, :code ],
      unique: true, name: "idx_cyber_rule_code"

    add_check_constraint :cyber_compliance_rules,
      "operator IN ('Equals','NotEquals')",
      name: "cyber_rule_operator"

    add_check_constraint :cyber_compliance_rules,
      "severity IN ('Low','Medium','High','Critical')",
      name: "cyber_rule_severity"

    add_check_constraint :cyber_compliance_rules,
      "maximum_age_days BETWEEN 1 AND 365",
      name: "cyber_rule_evidence_age"

    create_table :cyber_compliance_runs do |t|
      t.references :cyber_security_baseline, null: false,
        foreign_key: true,
        index: { name: "idx_cyber_compliance_run_baseline" }

      t.references :assessed_by, null: false,
        foreign_key: { to_table: :users }

      t.datetime :assessed_at, null: false
      t.integer :result_count, null: false, default: 0
      t.timestamps
    end

    create_table :cyber_compliance_results do |t|
      t.references :cyber_compliance_run, null: false,
        foreign_key: true,
        index: { name: "idx_cyber_result_run" }

      t.references :cyber_compliance_rule, null: false,
        foreign_key: true,
        index: { name: "idx_cyber_result_rule" }

      t.references :infrastructure_configuration_resource,
        null: false, foreign_key: true,
        index: { name: "idx_cyber_result_resource" }

      t.references :cmdb_configuration_item,
        foreign_key: true,
        index: { name: "idx_cyber_result_ci" }

      t.references :infrastructure_configuration_run,
        null: false, foreign_key: true,
        index: { name: "idx_cyber_result_discovery" }

      t.string :status, null: false
      t.text :rationale, null: false
      t.jsonb :evidence, null: false, default: {}
      t.datetime :observed_at, null: false
      t.timestamps
    end

    add_index :cyber_compliance_results,
      [ :cyber_compliance_run_id,
       :cyber_compliance_rule_id,
       :infrastructure_configuration_resource_id ],
      unique: true, name: "idx_cyber_result_unique"

    add_check_constraint :cyber_compliance_results,
      "status IN ('Compliant','NonCompliant'," \
      "'InsufficientEvidence','NotApplicable','Error')",
      name: "cyber_compliance_result_status"

    create_table :cyber_compliance_events do |t|
      t.references :cyber_security_baseline, null: false,
        foreign_key: true,
        index: { name: "idx_cyber_event_baseline" }

      t.references :cyber_compliance_result,
        foreign_key: true,
        index: { name: "idx_cyber_event_result" }

      t.references :cyber_finding, foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :cyber_compliance_events,
      :cyber_compliance_result_id,
      unique: true,
      where: "action = 'FindingRegistered'",
      name: "idx_cyber_result_registered_finding"
  end
end
