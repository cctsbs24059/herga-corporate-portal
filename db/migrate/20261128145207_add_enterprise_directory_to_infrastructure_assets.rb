# frozen_string_literal: true

class AddEnterpriseDirectoryToInfrastructureAssets < ActiveRecord::Migration[8.1]
  def change
    # ==========================================================
    # ENTERPRISE DIRECTORY ASSOCIATIONS
    # ==========================================================

    add_reference :infrastructure_assets,
                  :directory_domain,
                  null: true,
                  foreign_key: {
                    on_delete: :restrict
                  },
                  index: true

    add_reference :infrastructure_assets,
                  :directory_site,
                  null: true,
                  foreign_key: {
                    on_delete: :restrict
                  },
                  index: true

    add_reference :infrastructure_assets,
                  :directory_subnet,
                  null: true,
                  foreign_key: {
                    on_delete: :restrict
                  },
                  index: true

    # ==========================================================
    # ACTIVE DIRECTORY COMPUTER ACCOUNT ATTRIBUTES
    # ==========================================================

    add_column :infrastructure_assets,
               :ad_computer_account_name,
               :string,
               limit: 256

    add_column :infrastructure_assets,
               :ad_enabled,
               :boolean,
               null: true

    add_column :infrastructure_assets,
               :ad_last_logon_at,
               :datetime

    # ==========================================================
    # DOMAIN-AWARE INFRASTRUCTURE INDEXES
    # ==========================================================

    add_index :infrastructure_assets,
              [ :directory_domain_id, :hostname ],
              name: "idx_infra_assets_domain_hostname"

    add_index :infrastructure_assets,
              [ :directory_domain_id, :ad_computer_account_name ],
              name: "idx_infra_assets_domain_account"

    add_index :infrastructure_assets,
              [ :directory_domain_id, :status ],
              name: "idx_infra_assets_domain_status"

    add_index :infrastructure_assets,
              [ :directory_site_id, :status ],
              name: "idx_infra_assets_site_status"

    add_index :infrastructure_assets,
              :ad_enabled

    add_index :infrastructure_assets,
              :last_ad_sync_at
  end
end
