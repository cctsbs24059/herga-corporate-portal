class CreateEnterpriseReleaseManagement < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_releases do |t|
      t.string :release_number, null: false
      t.string :name, null: false, limit: 200
      t.string :version, null: false, limit: 100
      t.string :release_type, null: false
      t.string :status, null: false, default: "Draft"
      t.text :description, null: false

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.text :deployment_plan
      t.text :test_plan
      t.text :rollback_plan
      t.text :success_criteria

      t.datetime :planned_start_at
      t.datetime :planned_end_at
      t.datetime :deployment_started_at
      t.datetime :deployment_completed_at

      t.timestamps
    end

    add_index :enterprise_releases,
      :release_number, unique: true

    add_index :enterprise_releases, :status
    add_index :enterprise_releases, :release_type

    add_check_constraint :enterprise_releases,
      "release_type IN ('Major', 'Minor', 'Patch', 'Emergency')",
      name: "chk_enterprise_release_type"

    add_check_constraint :enterprise_releases,
      "status IN ('Draft', 'Planned', 'Ready', 'Deploying', 'Deployed', 'Failed', 'RolledBack', 'Cancelled')",
      name: "chk_enterprise_release_status"

    add_check_constraint :enterprise_releases,
      "planned_end_at IS NULL OR (planned_start_at IS NOT NULL AND planned_end_at > planned_start_at)",
      name: "chk_enterprise_release_period"

    add_check_constraint :enterprise_releases,
      "status IN ('Draft', 'Cancelled') OR (planned_start_at IS NOT NULL AND planned_end_at IS NOT NULL AND deployment_plan IS NOT NULL AND test_plan IS NOT NULL AND rollback_plan IS NOT NULL AND success_criteria IS NOT NULL)",
      name: "chk_enterprise_release_plan"

    add_check_constraint :enterprise_releases,
      "status NOT IN ('Deploying', 'Deployed', 'Failed', 'RolledBack') OR deployment_started_at IS NOT NULL",
      name: "chk_enterprise_release_started"

    add_check_constraint :enterprise_releases,
      "status NOT IN ('Deployed', 'RolledBack') OR deployment_completed_at IS NOT NULL",
      name: "chk_enterprise_release_completed"

    create_table :enterprise_release_changes do |t|
      t.references :enterprise_release, null: false,
        foreign_key: true

      t.references :change_request, null: false,
        foreign_key: true

      t.references :linked_by, null: false,
        foreign_key: { to_table: :users }

      t.text :rationale, null: false
      t.timestamps
    end

    add_index :enterprise_release_changes,
      [ :enterprise_release_id, :change_request_id ],
      unique: true,
      name: "idx_release_unique_change"

    create_table :enterprise_release_events do |t|
      t.references :enterprise_release, null: false,
        foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :evidence, null: false
      t.jsonb :previous_values, null: false, default: {}
      t.jsonb :new_values, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :enterprise_release_events,
      [ :enterprise_release_id, :occurred_at ],
      name: "idx_release_event_history"
  end
end
