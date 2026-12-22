class CreateEnterpriseOperationalMonitoring < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_monitoring_collectors do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :platform, null: false
      t.string :secret_env_key, null: false
      t.boolean :active, null: false, default: false

      t.references :registered_by, null: false,
                   foreign_key: { to_table: :users }

      t.references :approved_by,
                   foreign_key: { to_table: :users }

      t.datetime :approved_at
      t.timestamps
    end

    add_index :enterprise_monitoring_collectors,
              :code, unique: true

    add_check_constraint :enterprise_monitoring_collectors,
      "NOT active OR (approved_by_id IS NOT NULL AND " \
      "approved_at IS NOT NULL AND " \
      "approved_by_id <> registered_by_id)",
      name: "chk_emc_independent_approval"

    create_table :enterprise_collector_targets do |t|
      t.references :enterprise_monitoring_collector,
        null: false, foreign_key: true,
        index: { name: "idx_ect_collector" }

      t.references :enterprise_monitoring_target,
        null: false, foreign_key: true,
        index: { name: "idx_ect_target" }

      t.references :authorised_by, null: false,
        foreign_key: { to_table: :users }

      t.boolean :active, null: false, default: true
      t.text :rationale, null: false
      t.timestamps
    end

    add_index :enterprise_collector_targets,
      [ :enterprise_monitoring_collector_id,
       :enterprise_monitoring_target_id ],
      unique: true, name: "idx_ect_identity"

    create_table :enterprise_collection_executions do |t|
      t.references :enterprise_monitoring_collector,
        null: false, foreign_key: true,
        index: { name: "idx_ece_collector" }

      t.references :enterprise_monitoring_target,
        null: false, foreign_key: true,
        index: { name: "idx_ece_target" }

      t.references :submitted_by, null: false,
        foreign_key: { to_table: :users }

      t.string :execution_id, null: false
      t.string :source_sha256, null: false
      t.integer :sample_count, null: false, default: 0
      t.integer :event_count, null: false, default: 0
      t.datetime :observed_at, null: false
      t.datetime :received_at, null: false
      t.timestamps
    end

    add_index :enterprise_collection_executions,
      [ :enterprise_monitoring_collector_id, :execution_id ],
      unique: true, name: "idx_ece_execution"

    create_table :enterprise_operational_events do |t|
      t.references :enterprise_collection_execution,
        null: false, foreign_key: true,
        index: { name: "idx_eoe_execution" }

      t.references :enterprise_monitoring_target,
        null: false, foreign_key: true,
        index: { name: "idx_eoe_target" }

      t.string :source_event_id, null: false
      t.string :source, null: false
      t.string :severity, null: false
      t.string :category, null: false
      t.text :message, null: false
      t.string :fingerprint, null: false
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_index :enterprise_operational_events,
      [ :enterprise_monitoring_target_id, :fingerprint ],
      unique: true, name: "idx_eoe_fingerprint"

    add_index :enterprise_operational_events, :occurred_at

    create_table :enterprise_alert_rules do |t|
      t.references :enterprise_monitoring_target,
        null: false, foreign_key: true,
        index: { name: "idx_ear_target" }

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.string :name, null: false
      t.string :platform, null: false
      t.string :metric_name, null: false
      t.string :dimension, null: false, default: ""
      t.string :operator, null: false
      t.decimal :threshold, precision: 24, scale: 6,
                null: false

      t.integer :consecutive_breaches, null: false, default: 3
      t.integer :consecutive_recoveries, null: false, default: 2
      t.integer :maximum_age_seconds, null: false, default: 900
      t.string :severity, null: false
      t.boolean :active, null: false, default: false
      t.datetime :approved_at
      t.timestamps
    end

    add_check_constraint :enterprise_alert_rules,
      "NOT active OR (approved_by_id IS NOT NULL AND " \
      "approved_at IS NOT NULL AND " \
      "approved_by_id <> registered_by_id)",
      name: "chk_ear_independent_approval"

    create_table :enterprise_monitoring_alerts do |t|
      t.references :enterprise_alert_rule,
        null: false, foreign_key: true,
        index: { name: "idx_ema_rule" }

      t.references :acknowledged_by,
        foreign_key: { to_table: :users }

      t.string :status, null: false, default: "Active"
      t.string :severity, null: false
      t.decimal :last_value, precision: 24, scale: 6,
                null: false

      t.datetime :first_detected_at, null: false
      t.datetime :last_observed_at, null: false
      t.datetime :acknowledged_at
      t.datetime :resolved_at
      t.text :acknowledgement
      t.timestamps
    end

    add_index :enterprise_monitoring_alerts,
      :enterprise_alert_rule_id,
      unique: true,
      where: "status IN ('Active','Acknowledged')",
      name: "idx_ema_one_open"

    add_check_constraint :enterprise_monitoring_alerts,
      "status IN ('Active','Acknowledged','Resolved')",
      name: "chk_ema_status"
  end
end
