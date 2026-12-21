# frozen_string_literal: true

class AddUserDiscoveryToDirectoryDiscoveryRuns < ActiveRecord::Migration[8.1]
  TABLE = :directory_discovery_runs

  ORIGINAL_TYPES = [
    "Full",
    "Forest",
    "Domains",
    "Domain Controllers",
    "Sites",
    "Trusts",
    "Subnets",
    "Infrastructure"
  ].freeze

  ORIGINAL_COUNTERS = %w[
    forests_discovered
    domains_discovered
    domain_controllers_discovered
    sites_discovered
    trusts_discovered
    subnets_discovered
    objects_created
    objects_updated
    objects_unchanged
    objects_failed
    warning_count
    error_count
  ].freeze

  def up
    add_column TABLE,
               :users_discovered,
               :integer,
               default: 0,
               null: false

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_type"

    add_check_constraint TABLE,
                         type_expression(ORIGINAL_TYPES + [ "Users" ]),
                         name: "chk_directory_runs_type"

    remove_check_constraint TABLE,
                            name: "chk_directory_runs_counters"

    add_check_constraint TABLE,
                         counter_expression(
                           ORIGINAL_COUNTERS + [ "users_discovered" ]
                         ),
                         name: "chk_directory_runs_counters"
  end

  def down
    execute "LOCK TABLE directory_discovery_runs IN ACCESS EXCLUSIVE MODE"

    existing_user_history = connection.select_value(<<~SQL)
      SELECT COUNT(*)
      FROM directory_discovery_runs
      WHERE discovery_type = 'Users'
         OR users_discovered <> 0
    SQL

    if existing_user_history.to_i.positive?
      raise ActiveRecord::IrreversibleMigration,
            "User discovery history exists; rollback would destroy execution evidence"
    end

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

    remove_column TABLE, :users_discovered
  end

  private

  def type_expression(types)
    values = types.map { |value| connection.quote(value) }

    "discovery_type IN (#{values.join(', ')})"
  end

  def counter_expression(attributes)
    attributes.map do |attribute|
      "#{connection.quote_column_name(attribute)} >= 0"
    end.join(" AND ")
  end
end
