# frozen_string_literal: true

class CreateEnterpriseGrcFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :grc_risk_categories do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description, null: false
      t.boolean :active, null: false, default: false
      t.timestamps
    end

    add_index :grc_risk_categories, :code, unique: true

    create_table :grc_risks do |t|
      t.string :risk_number, null: false
      t.string :title, null: false
      t.text :description, null: false
      t.text :cause, null: false
      t.text :consequence, null: false
      t.string :status, null: false, default: "Identified"

      t.references :grc_risk_category,
                   null: false, foreign_key: true

      t.references :owner,
                   null: false,
                   foreign_key: { to_table: :users }

      t.references :registered_by,
                   null: false,
                   foreign_key: { to_table: :users }

      t.datetime :identified_at, null: false
      t.datetime :next_review_at
      t.datetime :closed_at
      t.timestamps
    end

    add_index :grc_risks, :risk_number, unique: true
    add_index :grc_risks, [ :status, :next_review_at ]

    add_check_constraint :grc_risks,
      "status IN ('Identified','Assessed','Treatment'," \
      "'PendingAcceptance','Accepted','Closed')",
      name: "grc_risk_valid_status"

    add_check_constraint :grc_risks,
      "(status = 'Closed') = (closed_at IS NOT NULL)",
      name: "grc_risk_closure_consistency"

    create_table :grc_risk_assessments do |t|
      t.references :grc_risk,
                   null: false, foreign_key: true

      t.references :assessed_by,
                   null: false,
                   foreign_key: { to_table: :users }

      t.integer :inherent_likelihood, null: false
      t.integer :inherent_impact, null: false
      t.integer :inherent_score, null: false
      t.string :inherent_level, null: false

      t.integer :residual_likelihood, null: false
      t.integer :residual_impact, null: false
      t.integer :residual_score, null: false
      t.string :residual_level, null: false

      t.text :rationale, null: false
      t.text :existing_controls, null: false
      t.text :evidence, null: false
      t.datetime :assessed_at, null: false
      t.timestamps
    end

    [ :inherent, :residual ].each do |prefix|
      add_check_constraint :grc_risk_assessments,
        "#{prefix}_likelihood BETWEEN 1 AND 5 AND " \
        "#{prefix}_impact BETWEEN 1 AND 5",
        name: "grc_#{prefix}_dimensions"

      add_check_constraint :grc_risk_assessments,
        "#{prefix}_score = " \
        "#{prefix}_likelihood * #{prefix}_impact",
        name: "grc_#{prefix}_score"

      add_check_constraint :grc_risk_assessments,
        "#{prefix}_level = CASE " \
        "WHEN #{prefix}_score >= 20 THEN 'Critical' " \
        "WHEN #{prefix}_score >= 12 THEN 'High' " \
        "WHEN #{prefix}_score >= 5 THEN 'Medium' " \
        "ELSE 'Low' END",
        name: "grc_#{prefix}_classification"
    end

    create_table :grc_risk_appetites do |t|
      t.references :grc_risk_category,
                   null: false, foreign_key: true

      t.references :approved_by,
                   null: true,
                   foreign_key: { to_table: :users }

      t.integer :appetite_score, null: false
      t.integer :tolerance_score, null: false
      t.string :status, null: false, default: "Draft"
      t.text :rationale, null: false
      t.datetime :approved_at
      t.timestamps
    end

    add_check_constraint :grc_risk_appetites,
      "appetite_score BETWEEN 1 AND 25 AND " \
      "tolerance_score BETWEEN appetite_score AND 25",
      name: "grc_appetite_thresholds"

    add_check_constraint :grc_risk_appetites,
      "status IN ('Draft','Approved','Retired')",
      name: "grc_appetite_status"

    add_check_constraint :grc_risk_appetites,
      "status <> 'Approved' OR " \
      "(approved_by_id IS NOT NULL AND approved_at IS NOT NULL)",
      name: "grc_appetite_approval"

    add_index :grc_risk_appetites,
      :grc_risk_category_id,
      unique: true,
      where: "status = 'Approved'",
      name: "idx_grc_one_approved_appetite"

    create_table :grc_risk_treatments do |t|
      t.references :grc_risk,
                   null: false, foreign_key: true

      t.references :assigned_to,
                   null: false,
                   foreign_key: { to_table: :users }

      t.string :strategy, null: false
      t.string :status, null: false, default: "Planned"
      t.text :description, null: false
      t.text :success_criteria, null: false
      t.text :completion_evidence
      t.datetime :due_at, null: false
      t.datetime :completed_at
      t.timestamps
    end

    add_check_constraint :grc_risk_treatments,
      "strategy IN ('Avoid','Mitigate','Transfer','Accept')",
      name: "grc_treatment_strategy"

    add_check_constraint :grc_risk_treatments,
      "status IN ('Planned','InProgress','Completed','Cancelled')",
      name: "grc_treatment_status"

    add_check_constraint :grc_risk_treatments,
      "status <> 'Completed' OR " \
      "(completed_at IS NOT NULL AND " \
      "completion_evidence IS NOT NULL AND " \
      "length(trim(completion_evidence)) >= 10)",
      name: "grc_treatment_completion"

    create_table :grc_risk_authorities do |t|
      t.references :user, null: false, foreign_key: true

      t.references :configured_by,
                   null: false,
                   foreign_key: { to_table: :users }

      t.integer :maximum_score, null: false
      t.boolean :active, null: false, default: false
      t.text :rationale, null: false
      t.datetime :valid_until, null: false
      t.timestamps
    end

    add_index :grc_risk_authorities,
      :user_id, unique: true,
      where: "active = TRUE",
      name: "idx_grc_active_authority"

    add_check_constraint :grc_risk_authorities,
      "maximum_score BETWEEN 1 AND 25",
      name: "grc_authority_score"

    add_check_constraint :grc_risk_authorities,
      "user_id <> configured_by_id",
      name: "grc_authority_independence"

    create_table :grc_risk_acceptances do |t|
      t.references :grc_risk,
                   null: false, foreign_key: true

      t.references :grc_risk_assessment,
                   null: false, foreign_key: true

      t.references :grc_risk_authority,
                   null: false, foreign_key: true

      t.references :decided_by,
                   null: false,
                   foreign_key: { to_table: :users }

      t.string :decision, null: false
      t.text :rationale, null: false
      t.datetime :decided_at, null: false
      t.datetime :expires_at
      t.jsonb :authority_snapshot, null: false, default: {}
      t.timestamps
    end

    add_check_constraint :grc_risk_acceptances,
      "decision IN ('Accepted','Rejected')",
      name: "grc_acceptance_decision"

    add_check_constraint :grc_risk_acceptances,
      "decision <> 'Accepted' OR " \
      "(expires_at IS NOT NULL AND expires_at > decided_at)",
      name: "grc_acceptance_expiry"

    {
      grc_risk_configuration_items: :cmdb_configuration_item,
      grc_risk_business_services: :cmdb_business_service,
      grc_risk_tickets: :itsm_ticket,
      grc_risk_changes: :change_request
    }.each do |table, target|
      create_table table do |t|
        t.references :grc_risk,
                     null: false, foreign_key: true

        t.references target,
                     null: false, foreign_key: true

        t.text :rationale, null: false
        t.timestamps
      end

      add_index table,
        [ :grc_risk_id, "#{target}_id" ],
        unique: true,
        name: "idx_#{table}_unique"
    end

    create_table :grc_risk_events do |t|
      t.references :grc_risk,
                   null: false, foreign_key: true

      t.references :actor,
                   null: false,
                   foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :grc_risk_events,
      [ :grc_risk_id, :occurred_at ],
      name: "idx_grc_risk_event_history"
  end
end
