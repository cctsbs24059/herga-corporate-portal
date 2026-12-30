class CreateEnterpriseCybersecurityFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :cyber_vulnerabilities do |t|
      t.string :reference, null: false
      t.string :title, null: false
      t.text :description, null: false
      t.text :remediation_guidance, null: false
      t.decimal :cvss_score, precision: 3, scale: 1
      t.string :severity, null: false
      t.timestamps
    end

    add_index :cyber_vulnerabilities, :reference, unique: true

    add_check_constraint :cyber_vulnerabilities,
      "cvss_score IS NULL OR cvss_score BETWEEN 0 AND 10",
      name: "cyber_vulnerability_cvss_range"

    add_check_constraint :cyber_vulnerabilities,
      "severity IN ('Informational','Low','Medium','High','Critical')",
      name: "cyber_vulnerability_severity"

    create_table :cyber_findings do |t|
      t.references :cyber_vulnerability, null: false,
                   foreign_key: true
      t.references :cmdb_configuration_item, null: false,
                   foreign_key: true
      t.references :owner, null: false,
                   foreign_key: { to_table: :users }
      t.references :registered_by, null: false,
                   foreign_key: { to_table: :users }

      t.string :finding_number, null: false
      t.string :priority, null: false
      t.string :status, null: false, default: "Identified"
      t.text :evidence, null: false
      t.datetime :identified_at, null: false
      t.datetime :due_at, null: false
      t.timestamps
    end

    add_index :cyber_findings, :finding_number, unique: true

    add_index :cyber_findings,
      [ :cyber_vulnerability_id, :cmdb_configuration_item_id ],
      unique: true, name: "idx_cyber_findings_unique_exposure"

    add_index :cyber_findings, [ :status, :due_at ]

    add_check_constraint :cyber_findings,
      "priority IN ('Low','Medium','High','Critical')",
      name: "cyber_finding_priority"

    add_check_constraint :cyber_findings,
      "status IN ('Identified','Confirmed','Remediation','PendingRetest','Closed')",
      name: "cyber_finding_status"

    create_table :cyber_finding_events do |t|
      t.references :cyber_finding, null: false,
                   foreign_key: true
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
