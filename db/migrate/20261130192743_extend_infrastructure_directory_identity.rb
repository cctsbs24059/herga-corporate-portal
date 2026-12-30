# frozen_string_literal: true

class ExtendInfrastructureDirectoryIdentity < ActiveRecord::Migration[8.1]
  def change
    add_column :infrastructure_assets,
               :ad_object_sid,
               :string,
               limit: 255

    add_column :infrastructure_assets,
               :ad_user_account_control,
               :bigint

    add_column :infrastructure_assets,
               :ad_operating_system_service_pack,
               :string,
               limit: 255

    add_column :infrastructure_assets,
               :ad_created_at,
               :datetime

    add_column :infrastructure_assets,
               :ad_changed_at,
               :datetime

    add_column :infrastructure_assets,
               :first_directory_discovered_at,
               :datetime

    add_column :infrastructure_assets,
               :last_directory_discovered_at,
               :datetime

    add_column :infrastructure_assets,
               :directory_discovery_status,
               :string,
               limit: 20,
               null: false,
               default: "Pending"

    add_column :infrastructure_assets,
               :directory_discovery_error,
               :text

    add_reference :infrastructure_assets,
                  :directory_discovery_run,
                  foreign_key: true,
                  index: {
                    name: "idx_infra_assets_discovery_run"
                  }

    add_index :infrastructure_assets,
              [ :directory_domain_id, :ad_object_sid ],
              unique: true,
              where: "directory_domain_id IS NOT NULL AND ad_object_sid IS NOT NULL",
              name: "idx_infra_assets_domain_sid"

    add_index :infrastructure_assets,
              :directory_discovery_status,
              name: "idx_infra_assets_discovery_status"

    add_index :infrastructure_assets,
              :last_directory_discovered_at,
              name: "idx_infra_assets_last_discovered"

    add_check_constraint :infrastructure_assets,
                         "directory_discovery_status IN ('Pending', 'Successful', 'Failed')",
                         name: "chk_infra_discovery_status"

    add_check_constraint :infrastructure_assets,
                         "ad_user_account_control IS NULL OR ad_user_account_control BETWEEN 0 AND 4294967295",
                         name: "chk_infra_ad_account_control"

    add_check_constraint :infrastructure_assets,
                         "first_directory_discovered_at IS NULL OR last_directory_discovered_at IS NULL OR last_directory_discovered_at >= first_directory_discovered_at",
                         name: "chk_infra_discovery_order"

    add_check_constraint :infrastructure_assets,
                         "directory_discovery_status <> 'Successful' OR (directory_domain_id IS NOT NULL AND ad_object_guid IS NOT NULL AND ad_object_sid IS NOT NULL AND first_directory_discovered_at IS NOT NULL AND last_directory_discovered_at IS NOT NULL)",
                         name: "chk_infra_successful_discovery"
  end
end
