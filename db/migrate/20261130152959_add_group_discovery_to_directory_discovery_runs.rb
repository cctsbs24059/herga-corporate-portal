# frozen_string_literal: true

class AddGroupDiscoveryToDirectoryDiscoveryRuns < ActiveRecord::Migration[8.1]
  TABLE = :directory_discovery_runs

  ORIGINAL_TYPES = [
    "Full",
    "Forest",
    "Domains",
    "Domain Controllers",
    "Sites",
    "Trusts",
    "Subnets",
    "Infrastructure",
    "Users"
  ].freeze

  ORIGINAL_COUNTERS = %w[
    forests_discovered
    domains_discovered
    domain_controllers_discovered
    sites_discovered
    trusts_discovered
    subnets_discovered
    users_discovered
    objects_created
    objects_updated
    objects_unchanged
    objects_failed
    warning_count
    error_count
  ].freeze

  GROUP_COUNTERS = %w[
    groups_discovered
    direct_memberships_discovered
    primary_memberships_discovered
    memberships_created
    memberships_updated
    memberships_unchanged
  ].freeze

  def up
    GROUP_COUNTERS.each do |attribute|
      add_column TABLE,
                 attribute,
                 :bigint,
                 default: 0,
                 null: false
    end

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_type"

    add_check_constraint TABLE,
                         type_expression(ORIGINAL_TYPES + [ "Groups" ]),
                         name: "chk_directory_runs_type"

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_counters"

    add_check_constraint TABLE,
                         counter_expression(
                           ORIGINAL_COUNTERS + GROUP_COUNTERS
                         ),
                         name: "chk_directory_runs_counters"

    add_reference :directory_group_memberships,
                  :directory_discovery_run,
                  null: true,
                  foreign_key: true,
                  index: {
                    name: "idx_dgm_discovery_run"
                  }
  end

  def down
    execute "LOCK TABLE directory_discovery_runs IN ACCESS EXCLUSIVE MODE"
    execute "LOCK TABLE directory_group_memberships IN ACCESS EXCLUSIVE MODE"

    conditions = [ "discovery_type = 'Groups'" ]

    conditions.concat(
      GROUP_COUNTERS.map do |attribute|
        "#{connection.quote_column_name(attribute)} <> 0"
      end
    )

    history = connection.select_value(
      "SELECT COUNT(*) FROM directory_discovery_runs WHERE " +
      conditions.join(" OR ")
    )

    provenance = connection.select_value(
      "SELECT COUNT(*) FROM directory_group_memberships " +
      "WHERE directory_discovery_run_id IS NOT NULL"
    )

    if history.to_i.positive? || provenance.to_i.positive?
      raise ActiveRecord::IrreversibleMigration,
            "Group discovery evidence exists; rollback would destroy provenance"
    end

    remove_reference :directory_group_memberships,
                     :directory_discovery_run,
                     foreign_key: true,
                     index: {
                       name: "idx_dgm_discovery_run"
                     }

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_type"

    add_check_constraint TABLE,
                         type_expression(ORIGINAL_TYPES),
                         name: "chk_directory_runs_type"

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_counters"

    add_check_constraint TABLE,
                         counter_expression(ORIGINAL_COUNTERS),
                         name: "chk_directory_runs_counters"

    GROUP_COUNTERS.each do |attribute|
      remove_column TABLE, attribute
    end
  end

  private

  def type_expression(types)
    values = types.map do |value|
      connection.quote(value)
    end

    "discovery_type IN (#{values.join(', ')})"
  end

  def counter_expression(attributes)
    attributes.map do |attribute|
      "#{connection.quote_column_name(attribute)} >= 0"
    end.join(" AND ")
  end
end
