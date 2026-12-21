class CreateEnterpriseMonitoringFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_monitoring_profiles do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :monitoring_type, null: false
      t.text :description, null: false
      t.integer :maximum_age_seconds, null: false, default: 900
      t.boolean :active, null: false, default: false
      t.references :registered_by, null: false,
                   foreign_key: { to_table: :users }
      t.references :approved_by,
                   foreign_key: { to_table: :users }
      t.datetime :approved_at
      t.timestamps
    end

    add_index :enterprise_monitoring_profiles, :code, unique: true

    add_check_constraint :enterprise_monitoring_profiles,
      "maximum_age_seconds BETWEEN 60 AND 86400",
      name: "chk_monitoring_profile_age"

    add_check_constraint :enterprise_monitoring_profiles,
      "NOT active OR (approved_by_id IS NOT NULL AND " \
      "approved_at IS NOT NULL AND approved_by_id <> registered_by_id)",
      name: "chk_monitoring_profile_approval"

    create_table :enterprise_monitoring_targets do |t|
      t.references :enterprise_monitoring_profile,
                   null: false, foreign_key: true,
                   index: { name: "idx_em_targets_profile" }

      t.references :cmdb_configuration_item,
                   null: false, foreign_key: true,
                   index: { name: "idx_em_targets_ci" }

      t.references :authorised_by, null: false,
                   foreign_key: { to_table: :users }

      t.boolean :active, null: false, default: true
      t.text :rationale, null: false
      t.timestamps
    end

    add_index :enterprise_monitoring_targets,
      [ :enterprise_monitoring_profile_id, :cmdb_configuration_item_id ],
      unique: true, name: "idx_em_target_identity"

    create_table :enterprise_monitoring_observations do |t|
      t.references :enterprise_monitoring_target,
                   null: false, foreign_key: true,
                   index: { name: "idx_em_observations_target" }

      t.string :source_system, null: false
      t.bigint :source_record_id, null: false
      t.string :health_status, null: false
      t.datetime :observed_at, null: false
      t.jsonb :evidence, null: false, default: {}
      t.timestamps
    end

    add_index :enterprise_monitoring_observations,
      [ :enterprise_monitoring_target_id, :source_system, :source_record_id ],
      unique: true, name: "idx_em_observation_identity"

    add_index :enterprise_monitoring_observations,
      [ :enterprise_monitoring_target_id, :observed_at, :id ],
      name: "idx_em_observation_chronology"

    add_check_constraint :enterprise_monitoring_observations,
      "health_status IN ('Healthy','Degraded','Unavailable','Unknown')",
      name: "chk_em_observation_health"

    create_table :enterprise_monitoring_events do |t|
      t.references :enterprise_monitoring_profile,
                   null: false, foreign_key: true,
                   index: { name: "idx_em_events_profile" }

      t.references :enterprise_monitoring_target,
                   foreign_key: true,
                   index: { name: "idx_em_events_target" }

      t.references :actor, null: false,
                   foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end
  end
end
