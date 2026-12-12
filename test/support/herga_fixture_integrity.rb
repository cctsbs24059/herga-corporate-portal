# frozen_string_literal: true

# HERGA Corporate Portal
# Restricted PostgreSQL fixture execution.
#
# Fixture DML executes with database referential integrity enabled.
# No system catalogue or trigger modification is performed here.

module HergaFixtureIntegrity
  class VerificationError < StandardError; end

  DATABASES = {
    "herga_portal_isolated_test" => "337320",
    "herga_portal_isolated_queue_test" => "332454"
  }.freeze

  ACCOUNT = "herga_portal_test_runner"
  OWNER = "herga_portal_test_owner"

  module PostgreSQLCompatibility
    def disable_referential_integrity
      HergaFixtureIntegrity.verify_connection!(self)
      yield
    end
  end

  def self.verify_connection!(adapter)
    unless Rails.env.test?
      raise VerificationError, "Test environment required"
    end

    identity = adapter.select_one(<<~SQL)
      SELECT
        current_database() AS database,
        current_user AS account,
        session_user AS session_account,
        d.oid::text AS oid,
        pg_get_userbyid(d.datdba) AS owner,
        host(inet_server_addr()) AS server_host,
        inet_server_port() AS server_port,
        current_setting('session_replication_role') AS replication_role
      FROM pg_database d
      WHERE d.datname = current_database()
    SQL

    valid =
      DATABASES[identity.fetch("database")] ==
        identity.fetch("oid") &&
      identity.fetch("account") == ACCOUNT &&
      identity.fetch("session_account") == ACCOUNT &&
      identity.fetch("owner") == OWNER &&
      identity.fetch("server_host") == "10.1.10.7" &&
      identity.fetch("server_port").to_i == 5432 &&
      identity.fetch("replication_role") == "origin"

    unless valid
      raise VerificationError, "Unexpected fixture database identity"
    end

    authority = adapter.select_one(<<~SQL)
      SELECT
        r.rolsuper,
        r.rolcreatedb,
        r.rolcreaterole,
        r.rolreplication,
        r.rolbypassrls,
        pg_has_role(
          current_user,
          'herga_portal_test_owner',
          'MEMBER'
        ) AS owner_membership,
        has_database_privilege(
          current_user,
          current_database(),
          'CREATE'
        ) AS database_create,
        has_schema_privilege(
          current_user,
          'public',
          'CREATE'
        ) AS schema_create,
        has_table_privilege(
          current_user,
          'pg_catalog.pg_constraint',
          'UPDATE'
        ) AS catalogue_update
      FROM pg_roles r
      WHERE r.rolname = current_user
    SQL

    unless authority && authority.values.all? { |v| v == false }
      raise VerificationError, "Unexpected fixture authority"
    end

    true
  end

  def self.install!
    unless Rails.env.test?
      raise VerificationError, "Test environment required"
    end

    unless ActiveRecord::VERSION::STRING == "8.1.4.1"
      raise VerificationError, "Unreviewed Active Record version"
    end

    unless ActiveRecord.maintain_test_schema == false
      raise VerificationError, "Automatic schema maintenance enabled"
    end

    unless ActiveRecord.verify_foreign_keys_for_fixtures == false
      raise VerificationError, "Privileged fixture verification enabled"
    end

    require "active_record/connection_adapters/postgresql_adapter"

    adapter = ActiveRecord::ConnectionAdapters::PostgreSQLAdapter

    unless adapter.ancestors.include?(PostgreSQLCompatibility)
      adapter.prepend(PostgreSQLCompatibility)
    end

    true
  end
end
