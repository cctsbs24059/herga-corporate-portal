class CreateEnterpriseTelemetrySamples < ActiveRecord::Migration[8.1]
  def change
    create_table :enterprise_telemetry_samples do |t|
      t.references :enterprise_monitoring_target,
                   null: false, foreign_key: true,
                   index: { name: "idx_ets_target" }

      t.references :imported_by, null: false,
                   foreign_key: { to_table: :users }

      t.string :platform, null: false
      t.string :collector_code, null: false
      t.string :execution_id, null: false
      t.string :metric_name, null: false
      t.string :dimension, null: false, default: ""
      t.string :unit, null: false
      t.decimal :metric_value, precision: 24, scale: 6,
                null: false

      t.datetime :observed_at, null: false
      t.string :source_sha256, null: false
      t.jsonb :metadata, null: false, default: {}
      t.timestamps
    end

    add_index :enterprise_telemetry_samples,
      [
        :enterprise_monitoring_target_id,
        :collector_code,
        :execution_id,
        :metric_name,
        :dimension
      ],
      unique: true,
      name: "idx_ets_sample_identity"

    add_index :enterprise_telemetry_samples,
      [ :enterprise_monitoring_target_id, :observed_at ],
      name: "idx_ets_chronology"

    add_check_constraint :enterprise_telemetry_samples,
      "platform IN ('Windows','Linux','HyperV','Network')",
      name: "chk_ets_platform"

    add_check_constraint :enterprise_telemetry_samples,
      "metric_value >= 0",
      name: "chk_ets_nonnegative"
  end
end
