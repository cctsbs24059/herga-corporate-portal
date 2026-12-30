class AddEnterpriseChangeGovernance < ActiveRecord::Migration[8.1]
  def change
    create_table :change_risk_assessments do |t|
      t.references :change_request, null: false,
        foreign_key: true, index: { unique: true }

      t.references :assessed_by, null: false,
        foreign_key: { to_table: :users }

      t.integer :likelihood, null: false
      t.integer :impact, null: false
      t.integer :score, null: false
      t.string :risk_level, null: false
      t.text :rationale, null: false
      t.text :mitigation, null: false
      t.jsonb :impact_evidence, null: false, default: {}
      t.datetime :assessed_at, null: false
      t.timestamps
    end

    add_check_constraint :change_risk_assessments,
      "likelihood BETWEEN 1 AND 5 AND impact BETWEEN 1 AND 5",
      name: "chk_change_risk_dimensions"

    add_check_constraint :change_risk_assessments,
      "score = likelihood * impact",
      name: "chk_change_risk_score"

    add_check_constraint :change_risk_assessments,
      "risk_level = CASE WHEN score >= 20 THEN 'Critical' WHEN score >= 12 THEN 'High' WHEN score >= 5 THEN 'Medium' ELSE 'Low' END",
      name: "chk_change_risk_classification"

    create_table :change_cab_memberships do |t|
      t.references :user, null: false,
        foreign_key: true, index: { unique: true }

      t.references :configured_by, null: false,
        foreign_key: { to_table: :users }

      t.string :membership_role, null: false, default: "Member"
      t.boolean :active, null: false, default: false
      t.text :rationale, null: false
      t.timestamps
    end

    add_check_constraint :change_cab_memberships,
      "membership_role IN ('Member','Chair')",
      name: "chk_change_cab_role"

    create_table :change_approval_decisions do |t|
      t.references :change_request, null: false,
        foreign_key: true

      t.references :change_risk_assessment, null: false,
        foreign_key: true

      t.references :decided_by, null: false,
        foreign_key: { to_table: :users }

      t.string :decision, null: false
      t.text :rationale, null: false
      t.datetime :decided_at, null: false
      t.timestamps
    end

    add_index :change_approval_decisions,
      [ :change_request_id, :decided_by_id ],
      unique: true, name: "idx_change_independent_decision"

    add_check_constraint :change_approval_decisions,
      "decision IN ('Approve','Reject')",
      name: "chk_change_approval_decision"
  end
end
