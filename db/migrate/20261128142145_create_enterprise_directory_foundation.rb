# frozen_string_literal: true

class CreateEnterpriseDirectoryFoundation < ActiveRecord::Migration[8.1]
  def change
    # ========================================================
    # ACTIVE DIRECTORY FORESTS
    # ========================================================

    create_table :directory_forests do |t|
      t.string :name, null: false, limit: 253
      t.string :root_domain, null: false, limit: 253
      t.string :display_name, limit: 255
      t.string :functional_level
      t.string :ad_object_guid, limit: 36

      t.string :status, null: false, default: "Active"
      t.string :discovery_status, null: false,
                                  default: "Pending"

      t.boolean :discovery_enabled, null: false,
                                    default: false

      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at

      t.text :last_discovery_error
      t.text :description
      t.text :notes

      t.timestamps
    end

    add_index :directory_forests,
              "lower(name)",
              unique: true,
              name: "idx_directory_forests_name"

    add_index :directory_forests,
              "lower(root_domain)",
              unique: true,
              name: "idx_directory_forests_root"

    add_index :directory_forests,
              :ad_object_guid,
              unique: true

    add_index :directory_forests, :status
    add_index :directory_forests, :discovery_status

    add_check_constraint :directory_forests,
                         "status IN ('Active', 'Inactive', 'Retired')",
                         name: "chk_directory_forests_status"

    add_check_constraint :directory_forests,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_forests_discovery"

    # ========================================================
    # ACTIVE DIRECTORY DOMAINS
    # ========================================================

    create_table :directory_domains do |t|
      t.references :directory_forest,
                   null: false,
                   foreign_key: true

      t.references :parent_domain,
                   null: true,
                   foreign_key: {
                     to_table: :directory_domains
                   }

      t.string :dns_name, null: false, limit: 253
      t.string :netbios_name, limit: 15
      t.string :display_name, limit: 255

      t.text :distinguished_name
      t.string :ad_object_guid, limit: 36
      t.string :domain_sid

      t.string :domain_type, null: false,
                             default: "Child"

      t.string :functional_level

      t.string :pdc_emulator
      t.string :rid_master
      t.string :infrastructure_master

      t.string :status, null: false,
                        default: "Active"

      t.string :discovery_status, null: false,
                                  default: "Pending"

      t.boolean :discovery_enabled, null: false,
                                    default: false

      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at

      t.text :last_discovery_error
      t.text :description
      t.text :notes

      t.timestamps
    end

    add_index :directory_domains,
              "lower(dns_name)",
              unique: true,
              name: "idx_directory_domains_dns"

    add_index :directory_domains,
              :ad_object_guid,
              unique: true

    add_index :directory_domains,
              :domain_sid,
              unique: true

    add_index :directory_domains,
              :netbios_name

    add_index :directory_domains,
              :domain_type

    add_index :directory_domains,
              :status

    add_index :directory_domains,
              :discovery_status

    add_index :directory_domains,
              :directory_forest_id,
              unique: true,
              where: "domain_type = 'Root'",
              name: "idx_directory_domains_one_root"

    add_check_constraint :directory_domains,
                         "domain_type IN ('Root', 'Child', 'Tree Root')",
                         name: "chk_directory_domains_type"

    add_check_constraint :directory_domains,
                         "status IN ('Active', 'Inactive', 'Retired', 'Unconfirmed')",
                         name: "chk_directory_domains_status"

    add_check_constraint :directory_domains,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_domains_discovery"

    add_check_constraint :directory_domains,
                         "parent_domain_id IS NULL OR parent_domain_id <> id",
                         name: "chk_directory_domains_self_parent"

    add_check_constraint :directory_domains,
                         "(domain_type IN ('Root', 'Tree Root') AND parent_domain_id IS NULL) OR (domain_type = 'Child' AND parent_domain_id IS NOT NULL)",
                         name: "chk_directory_domains_parent"
  end
end
