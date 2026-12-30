# frozen_string_literal: true

class CreateDirectoryGroupMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :directory_group_memberships do |t|
      t.references :directory_group,
                   null: false,
                   foreign_key: true,
                   index: false

      t.references :member_directory_user,
                   null: true,
                   foreign_key: { to_table: :directory_users },
                   index: false

      t.references :member_directory_group,
                   null: true,
                   foreign_key: { to_table: :directory_groups },
                   index: false

      t.references :member_directory_domain,
                   null: true,
                   foreign_key: { to_table: :directory_domains },
                   index: false

      t.text :member_distinguished_name, null: false
      t.uuid :member_object_guid
      t.string :member_object_sid, limit: 255

      t.string :identity_key,
               limit: 64,
               null: false

      t.string :membership_type,
               limit: 32,
               null: false,
               default: "Direct"

      t.string :member_type,
               limit: 32,
               null: false,
               default: "Unknown"

      t.string :resolution_status,
               limit: 32,
               null: false,
               default: "Unresolved"

      t.string :status,
               limit: 32,
               null: false,
               default: "Active"

      t.datetime :first_discovered_at, null: false
      t.datetime :last_discovered_at, null: false

      t.text :resolution_details

      t.timestamps
    end

    add_index :directory_group_memberships,
              [ :directory_group_id, :membership_type, :identity_key ],
              unique: true,
              name: "idx_dgm_unique_relationship"

    {
      member_directory_user_id: "idx_dgm_user",
      member_directory_group_id: "idx_dgm_nested_group",
      member_directory_domain_id: "idx_dgm_domain",
      member_object_sid: "idx_dgm_sid",
      member_object_guid: "idx_dgm_guid",
      resolution_status: "idx_dgm_resolution",
      member_type: "idx_dgm_member_type",
      membership_type: "idx_dgm_relationship_type",
      status: "idx_dgm_status",
      last_discovered_at: "idx_dgm_last_discovered"
    }.each do |column, name|
      add_index :directory_group_memberships,
                column,
                name: name
    end

    add_check_constraint :directory_group_memberships,
      "membership_type IN ('Direct', 'Primary')",
      name: "chk_dgm_membership_type"

    add_check_constraint :directory_group_memberships,
      "member_type IN ('User', 'Group', 'Computer', 'Foreign Security Principal', 'Other', 'Unknown')",
      name: "chk_dgm_member_type"

    add_check_constraint :directory_group_memberships,
      "resolution_status IN ('Resolved', 'Unresolved', 'Ambiguous')",
      name: "chk_dgm_resolution"

    add_check_constraint :directory_group_memberships,
      "status IN ('Active', 'Missing')",
      name: "chk_dgm_status"

    add_check_constraint :directory_group_memberships,
      "last_discovered_at >= first_discovered_at",
      name: "chk_dgm_observation_order"

    add_check_constraint :directory_group_memberships,
      "length(btrim(member_distinguished_name)) > 0",
      name: "chk_dgm_dn_present"

    add_check_constraint :directory_group_memberships,
      "identity_key ~ '^[0-9a-f]{64}$'",
      name: "chk_dgm_identity_key"

    add_check_constraint :directory_group_memberships,
      "NOT (member_directory_user_id IS NOT NULL AND member_directory_group_id IS NOT NULL)",
      name: "chk_dgm_exclusive_member"

    add_check_constraint :directory_group_memberships,
      <<~SQL.squish,
        (
          resolution_status = 'Resolved'
          AND member_directory_domain_id IS NOT NULL
          AND (
            (
              member_type = 'User'
              AND member_directory_user_id IS NOT NULL
              AND member_directory_group_id IS NULL
            )
            OR
            (
              member_type = 'Group'
              AND member_directory_group_id IS NOT NULL
              AND member_directory_user_id IS NULL
            )
          )
        )
        OR
        (
          resolution_status IN ('Unresolved', 'Ambiguous')
          AND member_directory_user_id IS NULL
          AND member_directory_group_id IS NULL
        )
      SQL
      name: "chk_dgm_resolution_consistency"
  end
end
