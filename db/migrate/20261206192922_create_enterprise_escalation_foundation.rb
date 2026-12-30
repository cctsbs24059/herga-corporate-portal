class CreateEnterpriseEscalationFoundation < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_escalation_policies do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description, null: false
      t.string :minimum_severity, null: false
      t.integer :minimum_alert_count, null: false, default: 1
      t.boolean :active, null: false, default: false

      t.references :registered_by,
        null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.datetime :approved_at
      t.timestamps
    end

    add_index :enterprise_escalation_policies,
      :code,
      unique: true

    add_check_constraint :enterprise_escalation_policies,
      "minimum_severity IN ('Medium', 'High', 'Critical')",
      name: "chk_eep_severity"

    add_check_constraint :enterprise_escalation_policies,
      "minimum_alert_count BETWEEN 1 AND 1000",
      name: "chk_eep_alert_count"

    add_check_constraint :enterprise_escalation_policies,
      "NOT active OR (approved_by_id IS NOT NULL AND " \
      "approved_at IS NOT NULL AND approved_by_id <> registered_by_id)",
      name: "chk_eep_independent_approval"

    create_table :enterprise_escalation_records do |t|
      t.references :enterprise_escalation_policy,
        null: false,
        foreign_key: true,
        index: { name: "idx_eer_policy" }

      t.references :enterprise_monitoring_alert,
        null: false,
        foreign_key: true,
        index: { name: "idx_eer_alert" }

      t.references :cmdb_configuration_item,
        null: false,
        foreign_key: true,
        index: { name: "idx_eer_ci" }

      t.references :itsm_ticket,
        foreign_key: true

      t.string :status, null: false, default: "PendingReview"
      t.text :rationale, null: false
      t.datetime :evaluated_at, null: false
      t.datetime :linked_at

      t.references :registered_by,
        null: false,
        foreign_key: { to_table: :users }

      t.timestamps
    end

    add_index :enterprise_escalation_records,
      [ :enterprise_escalation_policy_id,
       :enterprise_monitoring_alert_id ],
      unique: true,
      name: "idx_eer_unique_escalation"

    add_check_constraint :enterprise_escalation_records,
      "status IN ('PendingReview', 'Linked', 'Withdrawn')",
      name: "chk_eer_status"

    add_check_constraint :enterprise_escalation_records,
      "status <> 'Linked' OR " \
      "(itsm_ticket_id IS NOT NULL AND linked_at IS NOT NULL)",
      name: "chk_eer_linked_ticket"

    create_table :enterprise_escalation_events do |t|
      t.references :enterprise_escalation_policy,
        null: false,
        foreign_key: true,
        index: { name: "idx_eee_policy" }

      t.references :enterprise_escalation_record,
        foreign_key: true,
        index: { name: "idx_eee_record" }

      t.references :actor,
        null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end
  end
end
