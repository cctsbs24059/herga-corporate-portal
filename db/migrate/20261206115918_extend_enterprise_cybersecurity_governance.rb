class ExtendEnterpriseCybersecurityGovernance < ActiveRecord::Migration[8.1]
  def change
    add_column :cyber_findings, :remediation_evidence, :text
    add_column :cyber_findings, :remediation_submitted_at, :datetime

    add_reference :cyber_findings, :remediation_submitted_by,
      foreign_key: { to_table: :users }

    add_column :cyber_findings, :closed_at, :datetime

    add_reference :cyber_findings, :closed_by,
      foreign_key: { to_table: :users }

    add_column :cyber_findings, :recurrence_count, :integer,
      null: false, default: 0

    add_column :cyber_findings, :exception_requested_at, :datetime
    add_column :cyber_findings, :exception_request_rationale, :text

    add_check_constraint :cyber_findings,
      "recurrence_count >= 0",
      name: "cyber_recurrence_nonnegative"

    add_check_constraint :cyber_findings,
      "(status = 'Closed' AND closed_at IS NOT NULL AND closed_by_id IS NOT NULL) OR (status <> 'Closed' AND closed_at IS NULL AND closed_by_id IS NULL)",
      name: "cyber_closure_evidence"

    add_check_constraint :cyber_findings,
      "status <> 'PendingRetest' OR (remediation_submitted_at IS NOT NULL AND remediation_submitted_by_id IS NOT NULL AND remediation_evidence IS NOT NULL)",
      name: "cyber_retest_evidence"

    create_table :cyber_verifications do |t|
      t.references :cyber_finding, null: false, foreign_key: true
      t.references :verified_by, null: false,
        foreign_key: { to_table: :users }
      t.string :result, null: false
      t.text :evidence, null: false
      t.datetime :verified_at, null: false
      t.timestamps
    end

    add_check_constraint :cyber_verifications,
      "result IN ('Passed','Failed')",
      name: "cyber_verification_result"

    create_table :cyber_risk_exceptions do |t|
      t.references :cyber_finding, null: false, foreign_key: true
      t.references :requested_by, null: false,
        foreign_key: { to_table: :users }
      t.references :approved_by, null: false,
        foreign_key: { to_table: :users }
      t.text :rationale, null: false
      t.datetime :approved_at, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.timestamps
    end

    add_check_constraint :cyber_risk_exceptions,
      "requested_by_id <> approved_by_id",
      name: "cyber_exception_independence"

    add_check_constraint :cyber_risk_exceptions,
      "expires_at > approved_at AND expires_at <= approved_at + INTERVAL '90 days'",
      name: "cyber_exception_expiry"

    create_table :cyber_finding_links do |t|
      t.references :cyber_finding, null: false, foreign_key: true
      t.references :target, polymorphic: true, null: false
      t.references :linked_by, null: false,
        foreign_key: { to_table: :users }
      t.text :rationale, null: false
      t.timestamps
    end

    add_index :cyber_finding_links,
      [ :cyber_finding_id, :target_type, :target_id ],
      unique: true, name: "idx_cyber_unique_enterprise_link"

    add_check_constraint :cyber_finding_links,
      "target_type IN ('ItsmTicket','ChangeRequest','GrcRisk')",
      name: "cyber_link_target_type"
  end
end
