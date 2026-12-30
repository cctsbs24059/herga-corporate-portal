# frozen_string_literal: true

class CreateDirectoryUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :directory_users do |t|
      # Directory ownership
      t.references :directory_domain,
                   null: false,
                   foreign_key: true

      # Discovery provenance
      t.references :directory_discovery_run,
                   null: true,
                   foreign_key: true

      # Immutable Active Directory identity
      t.uuid :ad_object_guid, null: false
      t.string :object_sid, limit: 255

      # Account identity
      t.string :sam_account_name, null: false, limit: 256
      t.string :user_principal_name, limit: 1024
      t.text :distinguished_name, null: false

      # Personal identity
      t.string :given_name, limit: 255
      t.string :surname, limit: 255
      t.string :display_name, limit: 255
      t.string :initials, limit: 64

      # Organisational information
      t.string :department, limit: 255
      t.string :company, limit: 255
      t.string :job_title, limit: 255
      t.text :manager_distinguished_name
      t.string :employee_id, limit: 255
      t.string :employee_number, limit: 255

      # Contact information
      t.string :email, limit: 1024
      t.string :telephone_number, limit: 255
      t.string :mobile_number, limit: 255
      t.string :office, limit: 255

      # Account security
      t.bigint :user_account_control
      t.bigint :computed_user_account_control
      t.boolean :account_enabled
      t.boolean :account_locked
      t.boolean :account_expired
      t.boolean :password_expired
      t.boolean :password_never_expires
      t.boolean :password_change_required
      t.boolean :password_not_required
      t.boolean :smartcard_required

      # Account and password lifecycle
      t.datetime :account_expires_at
      t.datetime :password_last_set_at
      t.datetime :password_expires_at
      t.datetime :last_logon_timestamp
      t.datetime :lockout_at
      t.datetime :ad_created_at
      t.datetime :ad_changed_at

      # Inventory lifecycle
      t.string :status,
               null: false,
               default: "Active",
               limit: 32

      t.string :discovery_status,
               null: false,
               default: "Pending",
               limit: 32

      # Discovery synchronisation
      t.datetime :first_discovered_at
      t.datetime :last_discovered_at
      t.datetime :last_successful_discovery_at
      t.text :last_discovery_error

      # Administrative information
      t.text :description
      t.text :notes

      t.timestamps
    end

    add_index :directory_users,
              [ :directory_domain_id, :ad_object_guid ],
              unique: true,
              name: "idx_directory_users_domain_guid"

    add_index :directory_users,
              [ :directory_domain_id, :sam_account_name ],
              name: "idx_directory_users_domain_sam"

    add_index :directory_users,
              [ :directory_domain_id, :status ],
              name: "idx_directory_users_domain_status"

    add_index :directory_users, :object_sid
    add_index :directory_users, :user_principal_name
    add_index :directory_users, :display_name
    add_index :directory_users, :email
    add_index :directory_users, :department
    add_index :directory_users, :account_enabled
    add_index :directory_users, :account_locked
    add_index :directory_users, :discovery_status
    add_index :directory_users, :last_discovered_at

    add_check_constraint :directory_users,
                         "status IN ('Active', 'Missing', 'Retired')",
                         name: "chk_directory_users_status"

    add_check_constraint :directory_users,
                         "discovery_status IN ('Pending', 'Running', 'Successful', 'Partial', 'Failed')",
                         name: "chk_directory_users_discovery_status"

    add_check_constraint :directory_users,
                         "user_account_control >= 0",
                         name: "chk_directory_users_uac"

    add_check_constraint :directory_users,
                         "computed_user_account_control >= 0",
                         name: "chk_directory_users_computed_uac"

    add_check_constraint :directory_users,
                         "btrim(sam_account_name) <> ''",
                         name: "chk_directory_users_sam_present"

    add_check_constraint :directory_users,
                         "btrim(distinguished_name) <> ''",
                         name: "chk_directory_users_dn_present"
  end
end
