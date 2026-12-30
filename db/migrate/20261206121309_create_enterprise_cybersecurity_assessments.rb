class CreateEnterpriseCybersecurityAssessments < ActiveRecord::Migration[8.1]
  def change
    create_table :cyber_scanners do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :provider, null: false
      t.text :description, null: false
      t.boolean :active, null: false, default: false
      t.references :registered_by, null: false,
                   foreign_key: { to_table: :users }
      t.timestamps
    end

    add_index :cyber_scanners, :code, unique: true

    create_table :cyber_scan_targets do |t|
      t.references :cyber_scanner, null: false,
                   foreign_key: true
      t.references :cmdb_configuration_item, null: false,
                   foreign_key: true
      t.references :authorised_by, null: false,
                   foreign_key: { to_table: :users }
      t.text :rationale, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    add_index :cyber_scan_targets,
              [ :cyber_scanner_id, :cmdb_configuration_item_id ],
              unique: true,
              name: "idx_cyber_scan_target_identity"

    create_table :cyber_assessment_runs do |t|
      t.references :cyber_scanner, null: false,
                   foreign_key: true
      t.references :imported_by, null: false,
                   foreign_key: { to_table: :users }
      t.string :execution_id, null: false
      t.string :source_sha256, null: false
      t.string :status, null: false
      t.datetime :assessed_at, null: false
      t.datetime :imported_at, null: false
      t.integer :observation_count, null: false, default: 0
      t.timestamps
    end

    add_index :cyber_assessment_runs,
              [ :cyber_scanner_id, :execution_id ],
              unique: true,
              name: "idx_cyber_assessment_execution"

    add_index :cyber_assessment_runs,
              [ :cyber_scanner_id, :source_sha256 ],
              unique: true,
              name: "idx_cyber_assessment_digest"

    create_table :cyber_security_observations do |t|
      t.references :cyber_assessment_run, null: false,
                   foreign_key: true
      t.string :fingerprint, null: false
      t.string :asset_identity, null: false
      t.string :identity_type, null: false
      t.string :vulnerability_reference, null: false
      t.string :title, null: false
      t.text :description, null: false
      t.text :remediation_guidance, null: false
      t.decimal :cvss_score, precision: 3, scale: 1
      t.text :evidence, null: false
      t.jsonb :source_payload, null: false, default: {}
      t.timestamps
    end

    add_index :cyber_security_observations,
              [ :cyber_assessment_run_id, :fingerprint ],
              unique: true,
              name: "idx_cyber_observation_identity"

    create_table :cyber_observation_resolutions do |t|
      t.references :cyber_security_observation,
                   null: false, foreign_key: true,
                   index: { name: "idx_cyber_resolution_observation" }
      t.references :cmdb_configuration_item,
                   foreign_key: true
      t.references :cyber_finding, foreign_key: true
      t.references :resolved_by, null: false,
                   foreign_key: { to_table: :users }
      t.string :status, null: false
      t.text :rationale, null: false
      t.datetime :resolved_at, null: false
      t.timestamps
    end

    create_table :cyber_assessment_events do |t|
      t.references :cyber_scanner, null: false,
                   foreign_key: true
      t.references :cyber_assessment_run,
                   foreign_key: true
      t.references :actor, null: false,
                   foreign_key: { to_table: :users }
      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_check_constraint :cyber_assessment_runs,
      "status IN ('Imported', 'Partial')",
      name: "cyber_assessment_status"

    add_check_constraint :cyber_assessment_runs,
      "observation_count >= 0",
      name: "cyber_assessment_count"

    add_check_constraint :cyber_security_observations,
      "cvss_score IS NULL OR cvss_score BETWEEN 0 AND 10",
      name: "cyber_observation_cvss"

    add_check_constraint :cyber_security_observations,
      "identity_type IN ('canonical_key', 'fqdn', 'ci_id')",
      name: "cyber_observation_identity_type"

    add_check_constraint :cyber_observation_resolutions,
      "status IN ('Matched', 'Unmatched', 'Ambiguous', " \
      "'OutOfScope', 'Registered', 'Existing', 'Recurrence')",
      name: "cyber_resolution_status"

    add_check_constraint :cyber_observation_resolutions,
      "status NOT IN ('Registered', 'Existing', 'Recurrence') OR " \
      "(cyber_finding_id IS NOT NULL AND " \
      "cmdb_configuration_item_id IS NOT NULL)",
      name: "cyber_resolution_finding_required"
  end
end
