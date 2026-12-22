# frozen_string_literal: true

class CreateDirectorySitesAndDomainControllers < ActiveRecord::Migration[8.1]
  def change
    # ========================================================
    # ACTIVE DIRECTORY SITES
    # ========================================================

    create_table :directory_sites do |t|
      t.references :directory_forest,
                   null: false,
                   foreign_key: true

      t.string :name, null: false, limit: 255
      t.string :display_name, limit: 255
      t.text :distinguished_name
      t.string :ad_object_guid, limit: 36

      t.string :location
      t.string :status, null: false, default: "Active"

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

    add_index :directory_sites,
              "directory_forest_id, lower(name)",
              unique: true,
              name: "idx_directory_sites_forest_name"

    add_index :directory_sites,
              :ad_object_guid,
              unique: true

    add_index :directory_sites, :status
    add_index :directory_sites, :discovery_status

    add_check_constraint :directory_sites,
                         "status IN ('Active', 'Inactive', 'Retired')",
                         name: "chk_directory_sites_status"

    add_check_constraint :directory_sites,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_sites_discovery"

    # ========================================================
    # ACTIVE DIRECTORY DOMAIN CONTROLLERS
    # ========================================================

    create_table :directory_domain_controllers do |t|
      t.references :directory_domain,
                   null: false,
                   foreign_key: true

      t.references :directory_site,
                   null: true,
                   foreign_key: true

      t.references :infrastructure_asset,
                   null: true,
                   foreign_key: true,
                   index: { unique: true }

      t.string :hostname, null: false, limit: 255
      t.string :fqdn, null: false, limit: 253

      t.string :ipv4_address, limit: 45
      t.string :ipv6_address, limit: 45

      t.string :operating_system
      t.string :operating_system_version

      t.text :distinguished_name
      t.string :ad_object_guid, limit: 36

      t.boolean :global_catalog
      t.boolean :read_only

      t.boolean :pdc_emulator
      t.boolean :rid_master
      t.boolean :infrastructure_master
      t.boolean :schema_master
      t.boolean :domain_naming_master

      t.integer :ldap_port,
                null: false,
                default: 389

      t.integer :ldaps_port,
                null: false,
                default: 636

      t.integer :global_catalog_port,
                null: false,
                default: 3268

      t.integer :global_catalog_ssl_port,
                null: false,
                default: 3269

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

    add_index :directory_domain_controllers,
              "lower(fqdn)",
              unique: true,
              name: "idx_directory_dc_fqdn"

    add_index :directory_domain_controllers,
              :ad_object_guid,
              unique: true,
              name: "idx_directory_dc_guid"

    add_index :directory_domain_controllers,
              :hostname

    add_index :directory_domain_controllers,
              :global_catalog

    add_index :directory_domain_controllers,
              :read_only

    add_index :directory_domain_controllers,
              :status

    add_index :directory_domain_controllers,
              :discovery_status

    add_check_constraint :directory_domain_controllers,
                         "status IN ('Active', 'Maintenance', 'Inactive', 'Retired')",
                         name: "chk_directory_dc_status"

    add_check_constraint :directory_domain_controllers,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_dc_discovery"

    add_check_constraint :directory_domain_controllers,
                         "ldap_port BETWEEN 1 AND 65535 AND ldaps_port BETWEEN 1 AND 65535 AND global_catalog_port BETWEEN 1 AND 65535 AND global_catalog_ssl_port BETWEEN 1 AND 65535",
                         name: "chk_directory_dc_ports"
  end
end
