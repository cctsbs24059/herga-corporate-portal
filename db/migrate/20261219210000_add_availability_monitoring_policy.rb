# frozen_string_literal: true

class AddAvailabilityMonitoringPolicy < ActiveRecord::Migration[8.1]
  def change
    add_column :infrastructure_assets, :availability_monitoring_override, :string,
               null: false, default: "Inherit"
    add_column :infrastructure_assets, :availability_policy_changed_at, :datetime
    add_check_constraint :infrastructure_assets,
      "availability_monitoring_override IN ('Inherit', 'Enabled', 'Excluded')",
      name: "chk_infra_asset_availability_override"
    add_column :infrastructure_connectivity_results, :availability_eligible, :boolean,
               null: false, default: true
    add_column :infrastructure_monitoring_runs, :skipped_assets, :integer,
               null: false, default: 0
    add_check_constraint :infrastructure_monitoring_runs, "skipped_assets >= 0",
                         name: "chk_infra_run_skipped_assets"
    add_column :infrastructure_notifications, :policy_suppressed_at, :datetime
    add_column :infrastructure_notifications, :policy_suppression_reason, :string
    create_table :infrastructure_availability_policy_changes do |t|
      t.references :infrastructure_asset, null: false, foreign_key: true,
                   index: { name: "idx_infra_availability_policy_changes_asset" }
      t.references :user, null: false, foreign_key: true
      t.string :previous_override, null: false
      t.string :new_override, null: false
      t.text :reason, null: false
      t.datetime :created_at, null: false
    end
  end
end
