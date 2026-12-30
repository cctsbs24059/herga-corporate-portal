# frozen_string_literal: true

class CreateDirectoryTrustsAndSubnets < ActiveRecord::Migration[8.1]
  def change
    # ========================================================
    # ACTIVE DIRECTORY TRUST RELATIONSHIPS
    # ========================================================

    create_table :directory_trusts do |t|
      t.references :source_domain,
                   null: false,
                   foreign_key: {
                     to_table: :directory_domains
                   }

      t.references :target_domain,
                   null: true,
                   foreign_key: {
                     to_table: :directory_domains
                   }

      t.string :target_dns_name,
               null: false,
               limit: 253

      t.string :target_netbios_name,
               limit: 15

      t.string :direction,
               null: false,
               default: "Unknown"

      t.string :trust_type,
               null: false,
               default: "Unknown"

      t.string :trust_scope,
               null: false,
               default: "Unknown"

      t.boolean :intra_forest
      t.boolean :transitive
      t.boolean :forest_transitive
      t.boolean :selective_authentication
      t.boolean :sid_filtering_enabled

      t.bigint :trust_attributes

      t.text :distinguished_name
      t.string :ad_object_guid, limit: 36

      t.string :status,
               null: false,
               default: "Unconfirmed"

      t.string :discovery_status,
               null: false,
               default: "Pending"

      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at

      t.text :last_discovery_error
      t.text :description
      t.text :notes

      t.timestamps
    end

    add_index :directory_trusts,
              "source_domain_id, lower(target_dns_name)",
              unique: true,
              name: "idx_directory_trusts_source_target"

    add_index :directory_trusts,
              :ad_object_guid,
              unique: true

    add_index :directory_trusts, :direction
    add_index :directory_trusts, :trust_type
    add_index :directory_trusts, :trust_scope
    add_index :directory_trusts, :intra_forest
    add_index :directory_trusts, :status
    add_index :directory_trusts, :discovery_status

    add_check_constraint :directory_trusts,
                         "direction IN ('Inbound', 'Outbound', 'Bidirectional', 'Disabled', 'Unknown')",
                         name: "chk_directory_trusts_direction"

    add_check_constraint :directory_trusts,
                         "trust_type IN ('Uplevel', 'Downlevel', 'MIT', 'DCE', 'Unknown')",
                         name: "chk_directory_trusts_type"

    add_check_constraint :directory_trusts,
                         "trust_scope IN ('Intra-Forest', 'Forest', 'External', 'Realm', 'Unknown')",
                         name: "chk_directory_trusts_scope"

    add_check_constraint :directory_trusts,
                         "status IN ('Active', 'Inactive', 'Unconfirmed', 'Retired')",
                         name: "chk_directory_trusts_status"

    add_check_constraint :directory_trusts,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_trusts_discovery"

    add_check_constraint :directory_trusts,
                         "target_domain_id IS NULL OR source_domain_id <> target_domain_id",
                         name: "chk_directory_trusts_self_target"

    add_check_constraint :directory_trusts,
                         "trust_attributes IS NULL OR trust_attributes BETWEEN 0 AND 4294967295",
                         name: "chk_directory_trusts_attributes"

    # ========================================================
    # ACTIVE DIRECTORY NETWORK SUBNETS
    # ========================================================

    create_table :directory_subnets do |t|
      t.references :directory_forest,
                   null: false,
                   foreign_key: true

      t.references :directory_site,
                   null: true,
                   foreign_key: true

      t.cidr :network, null: false

      t.string :display_name, limit: 255
      t.string :location

      t.text :distinguished_name
      t.string :ad_object_guid, limit: 36

      t.string :status,
               null: false,
               default: "Active"

      t.string :discovery_status,
               null: false,
               default: "Pending"

      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at

      t.text :last_discovery_error
      t.text :description
      t.text :notes

      t.timestamps
    end

    add_index :directory_subnets,
              [ :directory_forest_id, :network ],
              unique: true,
              name: "idx_directory_subnets_forest_network"

    add_index :directory_subnets,
              :ad_object_guid,
              unique: true

    add_index :directory_subnets, :status
    add_index :directory_subnets, :discovery_status

    add_check_constraint :directory_subnets,
                         "status IN ('Active', 'Inactive', 'Retired')",
                         name: "chk_directory_subnets_status"

    add_check_constraint :directory_subnets,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_subnets_discovery"
  end
end
