class AddEnterpriseImplementationReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_implementation_reviews do |t|
      t.references :change_request, foreign_key: true
      t.references :enterprise_release, foreign_key: true

      t.references :reviewed_by, null: false,
        foreign_key: { to_table: :users }

      t.string :operational_outcome, null: false
      t.string :objective_result, null: false
      t.string :service_impact, null: false

      t.text :summary, null: false
      t.text :verification_evidence, null: false
      t.text :lessons_learned, null: false
      t.text :corrective_actions, null: false
      t.text :recovery_disposition, null: false

      t.jsonb :context_snapshot, null: false, default: {}
      t.datetime :reviewed_at, null: false

      t.timestamps
    end

    add_check_constraint :enterprise_implementation_reviews,
      "((change_request_id IS NOT NULL)::integer + (enterprise_release_id IS NOT NULL)::integer) = 1",
      name: "chk_pir_single_subject"

    add_check_constraint :enterprise_implementation_reviews,
      "operational_outcome IN ('Implemented', 'Deployed', 'Failed', 'RolledBack')",
      name: "chk_pir_outcome"

    add_check_constraint :enterprise_implementation_reviews,
      "objective_result IN ('Met', 'PartiallyMet', 'NotMet')",
      name: "chk_pir_objective"

    add_check_constraint :enterprise_implementation_reviews,
      "service_impact IN ('None', 'Minor', 'Major', 'Critical', 'Unknown')",
      name: "chk_pir_service_impact"

    add_index :enterprise_implementation_reviews,
      [ :change_request_id, :reviewed_at ],
      name: "idx_pir_change_history"

    add_index :enterprise_implementation_reviews,
      [ :enterprise_release_id, :reviewed_at ],
      name: "idx_pir_release_history"

    create_table :enterprise_governance_closures do |t|
      t.references :enterprise_implementation_review,
        null: false,
        foreign_key: true,
        index: { unique: true }

      t.references :change_request, foreign_key: true
      t.references :enterprise_release, foreign_key: true

      t.references :closed_by, null: false,
        foreign_key: { to_table: :users }

      t.string :operational_outcome, null: false
      t.text :rationale, null: false
      t.datetime :closed_at, null: false

      t.timestamps
    end

    add_check_constraint :enterprise_governance_closures,
      "((change_request_id IS NOT NULL)::integer + (enterprise_release_id IS NOT NULL)::integer) = 1",
      name: "chk_closure_single_subject"

    add_check_constraint :enterprise_governance_closures,
      "operational_outcome IN ('Implemented', 'Deployed', 'RolledBack')",
      name: "chk_closure_outcome"

    add_index :enterprise_governance_closures,
      :change_request_id,
      unique: true,
      where: "change_request_id IS NOT NULL",
      name: "idx_unique_change_closure"

    add_index :enterprise_governance_closures,
      :enterprise_release_id,
      unique: true,
      where: "enterprise_release_id IS NOT NULL",
      name: "idx_unique_release_closure"
  end
end
