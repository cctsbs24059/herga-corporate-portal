# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5g.2a - Persistent Enterprise Directory Group Schema
# ============================================================

class CreateDirectoryGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :directory_groups do |t|
      # Enterprise directory ownership and discovery provenance.

      t.references :directory_domain,
                   null: false,
                   foreign_key: true,
                   index: false

      t.references :directory_discovery_run,
                   null: true,
                   foreign_key: true,
                   index: false

      # Stable Active Directory identity.

      t.uuid :ad_object_guid, null: false
      t.string :object_sid, limit: 255

      # Directory naming attributes.

      t.string :sam_account_name, null: false, limit: 256
      t.string :common_name, limit: 255
      t.string :display_name, limit: 255
      t.text :distinguished_name, null: false

      # Group classification.

      t.bigint :group_type

      t.string :group_scope,
               null: false,
               default: "Unknown",
               limit: 32

      t.string :group_category,
               null: false,
               default: "Unknown",
               limit: 32

      # Security observations.

      t.boolean :security_enabled
      t.boolean :built_in
      t.integer :admin_count
      t.boolean :is_critical_system_object

      # Administrative and descriptive attributes.

      t.text :description
      t.text :managed_by_distinguished_name
      t.string :email, limit: 1024
      t.text :notes

      # Membership discovery observations.

      t.bigint :direct_member_count

      t.string :membership_discovery_status,
               null: false,
               default: "Pending",
               limit: 32

      t.datetime :last_membership_discovery_at

      # Active Directory timestamps.

      t.datetime :ad_created_at
      t.datetime :ad_changed_at

      # Persistent lifecycle.

      t.string :status,
               null: false,
               default: "Active",
               limit: 32

      t.string :discovery_status,
               null: false,
               default: "Pending",
               limit: 32

      # Discovery audit and observation timestamps.

      t.datetime :first_discovered_at
      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at
      t.text :last_discovery_error

      t.timestamps
    end

    # ========================================================
    # IDENTITY AND ASSOCIATION INDEXES
    # ========================================================

    add_index :directory_groups,
              [ :directory_domain_id, :ad_object_guid ],
              unique: true,
              name: "idx_directory_groups_domain_guid"

    add_index :directory_groups,
              :directory_discovery_run_id,
              name: "idx_directory_groups_discovery_run"

    add_index :directory_groups,
              :object_sid,
              name: "idx_directory_groups_sid"

    add_index :directory_groups,
              [ :directory_domain_id, :sam_account_name ],
              name: "idx_directory_groups_domain_sam"

    # ========================================================
    # CLASSIFICATION AND INVENTORY INDEXES
    # ========================================================

    add_index :directory_groups,
              :group_scope,
              name: "idx_directory_groups_scope"

    add_index :directory_groups,
              :group_category,
              name: "idx_directory_groups_category"

    add_index :directory_groups,
              :security_enabled,
              name: "idx_directory_groups_security"

    add_index :directory_groups,
              :built_in,
              name: "idx_directory_groups_builtin"

    add_index :directory_groups,
              [ :directory_domain_id, :status ],
              name: "idx_directory_groups_domain_status"

    add_index :directory_groups,
              :discovery_status,
              name: "idx_directory_groups_discovery_status"

    add_index :directory_groups,
              :membership_discovery_status,
              name: "idx_directory_groups_membership_status"

    add_index :directory_groups,
              :last_discovered_at,
              name: "idx_directory_groups_last_discovered"

    add_index :directory_groups,
              :last_membership_discovery_at,
              name: "idx_directory_groups_last_membership"

    add_index :directory_groups,
              :display_name,
              name: "idx_directory_groups_display_name"

    # ========================================================
    # DATABASE INTEGRITY CONSTRAINTS
    # ========================================================

    add_check_constraint :directory_groups,
                         "status IN ('Active', 'Missing', 'Retired')",
                         name: "chk_directory_groups_status"

    add_check_constraint :directory_groups,
                         "discovery_status IN ('Pending', 'Successful', 'Failed')",
                         name: "chk_directory_groups_discovery_status"

    add_check_constraint :directory_groups,
                         "group_scope IN ('Global', 'Universal', 'Domain Local', 'Builtin Local', 'Unknown')",
                         name: "chk_directory_groups_scope"

    add_check_constraint :directory_groups,
                         "group_category IN ('Security', 'Distribution', 'Unknown')",
                         name: "chk_directory_groups_category"

    add_check_constraint :directory_groups,
                         "membership_discovery_status IN ('Pending', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_groups_membership_status"

    add_check_constraint :directory_groups,
                         "direct_member_count IS NULL OR direct_member_count >= 0",
                         name: "chk_directory_groups_member_count"

    add_check_constraint :directory_groups,
                         "admin_count IS NULL OR admin_count >= 0",
                         name: "chk_directory_groups_admin_count"

    add_check_constraint :directory_groups,
                         "length(btrim(sam_account_name)) > 0",
                         name: "chk_directory_groups_sam_present"

    add_check_constraint :directory_groups,
                         "length(btrim(distinguished_name)) > 0",
                         name: "chk_directory_groups_dn_present"

    add_check_constraint :directory_groups,
                         "first_discovered_at IS NULL OR last_discovered_at IS NULL OR last_discovered_at >= first_discovered_at",
                         name: "chk_directory_groups_observation_order"

    add_check_constraint :directory_groups,
                         "last_successful_discovery_at IS NULL OR last_discovered_at IS NULL OR last_successful_discovery_at <= last_discovered_at",
                         name: "chk_directory_groups_success_order"
  end
end
