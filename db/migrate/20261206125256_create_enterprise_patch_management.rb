class CreateEnterprisePatchManagement < ActiveRecord::Migration[8.1]
  def change
    create_table :cyber_patches do |t|
      t.string :reference, null: false
      t.string :vendor, null: false
      t.string :product, null: false
      t.string :title, null: false
      t.string :severity, null: false
      t.text :description, null: false
      t.text :applicability, null: false
      t.date :released_on, null: false

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.timestamps
    end

    add_index :cyber_patches,
      [ :vendor, :reference, :product ],
      unique: true, name: "idx_cyber_patch_identity"

    add_check_constraint :cyber_patches,
      "severity IN ('Low','Medium','High','Critical')",
      name: "cyber_patch_severity"

    create_table :cyber_patch_campaigns do |t|
      t.string :campaign_number, null: false
      t.string :title, null: false
      t.text :description, null: false
      t.string :status, null: false, default: "Draft"

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.references :closed_by,
        foreign_key: { to_table: :users }

      t.datetime :due_at, null: false
      t.datetime :approved_at
      t.datetime :closed_at
      t.timestamps
    end

    add_index :cyber_patch_campaigns,
      :campaign_number, unique: true

    add_check_constraint :cyber_patch_campaigns,
      "status IN ('Draft','Approved','Closed')",
      name: "cyber_patch_campaign_status"

    add_check_constraint :cyber_patch_campaigns,
      "(status = 'Draft' AND approved_by_id IS NULL " \
      "AND approved_at IS NULL) OR " \
      "(status IN ('Approved','Closed') " \
      "AND approved_by_id IS NOT NULL " \
      "AND approved_at IS NOT NULL " \
      "AND approved_by_id <> owner_id " \
      "AND approved_by_id <> registered_by_id)",
      name: "cyber_patch_campaign_approval"

    add_check_constraint :cyber_patch_campaigns,
      "(status = 'Closed' AND closed_at IS NOT NULL " \
      "AND closed_by_id IS NOT NULL " \
      "AND closed_by_id <> owner_id " \
      "AND closed_by_id <> registered_by_id) OR " \
      "(status <> 'Closed' AND closed_at IS NULL " \
      "AND closed_by_id IS NULL)",
      name: "cyber_patch_campaign_closure"

    create_table :cyber_patch_exposures do |t|
      t.references :cyber_patch, null: false,
        foreign_key: true

      t.references :cmdb_configuration_item, null: false,
        foreign_key: true

      t.references :cyber_patch_campaign,
        foreign_key: true

      t.references :cyber_finding,
        foreign_key: true

      t.references :change_request,
        foreign_key: true

      t.references :owner, null: false,
        foreign_key: { to_table: :users }

      t.references :registered_by, null: false,
        foreign_key: { to_table: :users }

      t.references :deployed_by,
        foreign_key: { to_table: :users }

      t.references :verified_by,
        foreign_key: { to_table: :users }

      t.string :status, null: false, default: "Missing"
      t.string :priority, null: false
      t.text :evidence, null: false
      t.text :deployment_evidence

      t.datetime :assessed_at, null: false
      t.datetime :due_at, null: false
      t.datetime :scheduled_at
      t.datetime :deployed_at
      t.datetime :verified_at
      t.timestamps
    end

    add_index :cyber_patch_exposures,
      [ :cyber_patch_id, :cmdb_configuration_item_id ],
      unique: true, name: "idx_cyber_patch_unique_exposure"

    add_index :cyber_patch_exposures,
      [ :status, :due_at ]

    add_check_constraint :cyber_patch_exposures,
      "status IN ('Missing','Planned','Scheduled'," \
      "'Deployed','Verified')",
      name: "cyber_patch_exposure_status"

    add_check_constraint :cyber_patch_exposures,
      "priority IN ('Low','Medium','High','Critical')",
      name: "cyber_patch_exposure_priority"

    add_check_constraint :cyber_patch_exposures,
      "(status <> 'Verified') OR " \
      "(verified_at IS NOT NULL AND verified_by_id IS NOT NULL " \
      "AND deployed_by_id IS NOT NULL " \
      "AND verified_by_id <> owner_id " \
      "AND verified_by_id <> registered_by_id " \
      "AND verified_by_id <> deployed_by_id)",
      name: "cyber_patch_independent_verification"

    create_table :cyber_patch_verifications do |t|
      t.references :cyber_patch_exposure, null: false,
        foreign_key: true

      t.references :verified_by, null: false,
        foreign_key: { to_table: :users }

      t.string :result, null: false
      t.text :evidence, null: false
      t.datetime :verified_at, null: false
      t.timestamps
    end

    add_check_constraint :cyber_patch_verifications,
      "result IN ('Passed','Failed')",
      name: "cyber_patch_verification_result"

    create_table :cyber_patch_exceptions do |t|
      t.references :cyber_patch_exposure, null: false,
        foreign_key: true

      t.references :requested_by, null: false,
        foreign_key: { to_table: :users }

      t.references :approved_by,
        foreign_key: { to_table: :users }

      t.string :status, null: false, default: "Requested"
      t.text :rationale, null: false
      t.text :decision_rationale
      t.datetime :requested_at, null: false
      t.datetime :approved_at
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.timestamps
    end

    add_check_constraint :cyber_patch_exceptions,
      "status IN ('Requested','Approved','Rejected','Revoked')",
      name: "cyber_patch_exception_status"

    add_check_constraint :cyber_patch_exceptions,
      "approved_by_id IS NULL OR " \
      "approved_by_id <> requested_by_id",
      name: "cyber_patch_exception_independence"

    add_check_constraint :cyber_patch_exceptions,
      "expires_at > requested_at AND " \
      "expires_at <= requested_at + INTERVAL '90 days'",
      name: "cyber_patch_exception_duration"

    create_table :cyber_patch_events do |t|
      t.references :cyber_patch_exposure,
        foreign_key: true

      t.references :cyber_patch_campaign,
        foreign_key: true

      t.references :cyber_patch,
        foreign_key: true

      t.references :actor, null: false,
        foreign_key: { to_table: :users }

      t.string :action, null: false
      t.text :rationale, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :occurred_at, null: false
      t.timestamps
    end

    add_check_constraint :cyber_patch_events,
      "num_nonnulls(cyber_patch_exposure_id, " \
      "cyber_patch_campaign_id, cyber_patch_id) = 1",
      name: "cyber_patch_event_subject"
  end
end
