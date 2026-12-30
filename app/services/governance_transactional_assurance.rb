# frozen_string_literal: true

# HERGA Corporate Portal
# Explicit isolated transactional assurance.
#
# This context establishes test environment eligibility only.
# Existing application authorisation remains mandatory.
#
# No production or development eligibility is granted.
# No database configuration, privileges or constraints are changed.

class GovernanceTransactionalAssurance
  class VerificationError < StandardError; end

  CONTEXT_KEY = :herga_governance_transactional_assurance

  PRIMARY_DATABASE = "herga_portal_isolated_test".freeze
  PRIMARY_OID = 337320
  ACCOUNT = "herga_portal_test_runner".freeze
  OWNER = "herga_portal_test_owner".freeze
  SERVER = "10.1.10.7".freeze
  PORT = 5432

  class << self
    def active?
      return false unless Rails.env.test?

      context = Thread.current[CONTEXT_KEY]
      return false unless context

      connection = ApplicationRecord.connection

      return false unless context[:connection].equal?(connection)
      return false unless connection.transaction_open?
      return false unless connection.open_transactions >=
                          context[:transaction_depth]

      verify_primary!(connection)

      true
    rescue StandardError
      false
    end

    def run
      raise VerificationError, "Test environment required" unless
        Rails.env.test?

      raise VerificationError, "Block required" unless block_given?

      if Thread.current[CONTEXT_KEY]
        raise VerificationError, "Nested assurance context prohibited"
      end

      HergaTestDatabaseGuard.verify!
      HergaTestDatabaseGuard.verify_connections!

      require Rails.root.join("config/herga_test_schema_freshness")
      HergaTestSchemaFreshness.verify!

      connection = ApplicationRecord.connection

      verify_primary!(connection)

      if connection.transaction_open?
        raise VerificationError,
              "Independent outer transaction required"
      end

      result = nil
      completed = false

      begin
        ApplicationRecord.transaction do
          Thread.current[CONTEXT_KEY] = {
            connection: connection,
            transaction_depth: connection.open_transactions
          }.freeze

          begin
            unless active?
              raise VerificationError,
                    "Transactional assurance activation failed"
            end

            result = yield

            unless active?
              raise VerificationError,
                    "Transactional assurance boundary lost"
            end

            completed = true
          ensure
            Thread.current[CONTEXT_KEY] = nil
          end

          raise ActiveRecord::Rollback
        end
      ensure
        Thread.current[CONTEXT_KEY] = nil
      end

      unless completed
        raise VerificationError,
              "Assurance block did not complete"
      end

      if connection.transaction_open?
        raise VerificationError,
              "Unexpected remaining transaction"
      end

      result
    end

    private

    def verify_primary!(connection)
      identity = connection.select_one(<<~SQL)
        SELECT current_database() AS database,
               current_user AS current_role,
               session_user AS session_role,
               d.oid AS database_oid,
               pg_get_userbyid(d.datdba) AS database_owner,
               host(inet_server_addr()) AS server_address,
               inet_server_port() AS server_port,
               current_setting('session_replication_role')
                 AS replication_role
        FROM pg_database d
        WHERE d.datname = current_database()
      SQL

      valid =
        identity &&
        identity["database"] == PRIMARY_DATABASE &&
        identity["database_oid"].to_i == PRIMARY_OID &&
        identity["current_role"] == ACCOUNT &&
        identity["session_role"] == ACCOUNT &&
        identity["database_owner"] == OWNER &&
        identity["server_address"] == SERVER &&
        identity["server_port"].to_i == PORT &&
        identity["replication_role"] == "origin"

      unless valid
        raise VerificationError,
              "Unexpected primary database identity"
      end

      authority = connection.select_one(<<~SQL)
        SELECT r.rolsuper,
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
               ) AS schema_create
        FROM pg_roles r
        WHERE r.rolname = current_user
      SQL

      unless authority && authority.values.all? { |v| v == false }
        raise VerificationError,
              "Unexpected database authority"
      end

      true
    end
  end
end
