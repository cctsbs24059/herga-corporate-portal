# frozen_string_literal: true

module Herga
  module DatabaseSecurity
    class EvidenceProvisioner
      TABLES = %w[
        cmdb_governance_events
        cmdb_lifecycle_events
        cmdb_reconciliation_events
        cmdb_resource_evidence_executions
        cmdb_resource_evidence_observations
        enterprise_collection_executions
        enterprise_monitoring_events
        enterprise_operational_events
        enterprise_telemetry_samples
      ].sort.map(&:freeze).freeze

      FUNCTION_NAME =
        "public.herga_reject_evidence_mutation".freeze

      TRIGGER_NAME =
        "herga_evidence_append_only".freeze

      DATABASE_PATTERN =
        /\Aherga_portal_reconstruction_[a-z0-9_]+\z/

      OWNER_PATTERN =
        /\Aherga_reconstruction_owner_[a-z0-9_]+\z/

      RUNTIME_PATTERN =
        /\Aherga_reconstruction_runtime_[a-z0-9_]+\z/

      def initialize(
        connection:,
        database:,
        owner_role:,
        runtime_role:
      )
        @connection = connection
        @database = database.to_s.dup.freeze
        @owner_role = owner_role.to_s.dup.freeze
        @runtime_role = runtime_role.to_s.dup.freeze

        verify_scope!
      end

      def provision!
        verify_scope!
        verify_identity!

        connection.transaction(requires_new: true) do
          connection.execute(
            "SET LOCAL lock_timeout = '5s'"
          )

          connection.execute(
            "SET LOCAL statement_timeout = '60s'"
          )

          connection.execute(
            "SELECT pg_advisory_xact_lock(20261212, 93433)"
          )

          verify_identity!
          verify_role_authority!

          TABLES.each do |table|
            verify_table!(table)
            connection.execute(
              "LOCK TABLE public.#{connection.quote_column_name(table)} " \
              "IN ACCESS EXCLUSIVE MODE"
            )
          end

          verify_table_ownership!

          if protection_exists?
            verify!
          else
            verify_unprotected_contract!
            create_function!
            create_triggers!
            verify!
          end
        end

        true
      end

      def verify!
        verify_scope!
        verify_identity!
        verify_role_authority!
        verify_table_ownership!
        verify_function!

        TABLES.each do |table|
          verify_trigger!(table)
          verify_privileges!(table)
        end

        true
      end

      private

      attr_reader :connection,
                  :database,
                  :owner_role,
                  :runtime_role

      def verify_scope!
        raise "Unsafe reconstruction database" unless
          DATABASE_PATTERN.match?(database)

        raise "Unsafe reconstruction owner" unless
          OWNER_PATTERN.match?(owner_role)

        raise "Unsafe reconstruction runtime" unless
          RUNTIME_PATTERN.match?(runtime_role)

        raise "Identical owner and runtime roles" if
          owner_role == runtime_role
      end

      def verify_identity!
        identity = connection.select_one(<<~SQL)
          SELECT
            current_database() AS database,
            current_user AS current_role,
            session_user AS session_role
        SQL

        expected = {
          "database" => database,
          "current_role" => owner_role,
          "session_role" => owner_role
        }

        raise "Reconstruction identity mismatch" unless
          identity == expected
      end

      def verify_role_authority!
        [ owner_role, runtime_role ].each do |role|
          authority = connection.select_one(<<~SQL)
            SELECT
              rolsuper,
              rolcreatedb,
              rolcreaterole,
              rolreplication,
              rolbypassrls
            FROM pg_roles
            WHERE rolname = #{connection.quote(role)}
          SQL

          raise "Unsafe role authority: #{role}" unless
            authority &&
            authority.values.all? { |value| value == false }

          operational_access =
            connection.select_all(<<~SQL).to_a
              SELECT
                datname,
                has_database_privilege(
                  #{connection.quote(role)},
                  datname,
                  'CONNECT'
                ) AS allowed
              FROM pg_database
              WHERE datname IN (
                'herga_portal_development',
                'herga_portal_development_queue',
                'herga_portal_isolated_test',
                'herga_portal_isolated_queue_test'
              )
            SQL

          raise "Unsafe database access: #{role}" unless
            operational_access.length == 4 &&
            operational_access.all? do |entry|
              entry["allowed"] == false
            end
        end

        membership = connection.select_value(<<~SQL)
          SELECT pg_has_role(
            #{connection.quote(runtime_role)},
            #{connection.quote(owner_role)},
            'MEMBER'
          )
        SQL

        raise "Runtime inherits owner authority" unless
          membership == false

        schema_create = connection.select_value(<<~SQL)
          SELECT has_schema_privilege(
            #{connection.quote(runtime_role)},
            'public',
            'CREATE'
          )
        SQL

        raise "Runtime has schema creation authority" unless
          schema_create == false
      end

      def verify_table!(table)
        raise "Unsafe reconstruction evidence table" unless TABLES.include?(table)
      end

      def verify_table_ownership!
        TABLES.each do |table|
          verify_table!(table)
          metadata = connection.select_one(<<~SQL)
            SELECT
              pg_get_userbyid(relowner) AS owner,
              relkind
            FROM pg_class
            WHERE oid = #{connection.quote("public.#{table}")}::regclass
          SQL

          raise "Unexpected ownership: #{table}" unless
            metadata &&
            metadata["owner"] == owner_role &&
            metadata["relkind"] == "r"
        end
      end

      def protection_exists?
        count = connection.select_value(<<~SQL).to_i
          SELECT count(*)
          FROM pg_proc p
          JOIN pg_namespace n
            ON n.oid = p.pronamespace
          WHERE n.nspname = 'public'
            AND p.proname = 'herga_reject_evidence_mutation'
        SQL

        raise "Ambiguous protection function" if count > 1

        count == 1
      end

      def privileges(table)
        verify_table!(table)
        %w[
          SELECT INSERT UPDATE DELETE TRUNCATE TRIGGER
        ].to_h do |privilege|
          allowed = connection.select_value(<<~SQL)
            SELECT has_table_privilege(
              #{connection.quote(runtime_role)},
              #{connection.quote("public.#{table}")},
              #{connection.quote(privilege)}
            )
          SQL

          [ privilege, allowed ]
        end
      end

      def verify_unprotected_contract!
        TABLES.each do |table|
          verify_table!(table)
          count = connection.select_value(<<~SQL).to_i
            SELECT count(*)
            FROM pg_trigger
            WHERE tgrelid = #{connection.quote("public.#{table}")}::regclass
              AND NOT tgisinternal
          SQL

          raise "Unexpected existing trigger: #{table}" unless
            count.zero?

          actual = privileges(table)

          raise "Invalid initial ACL: #{table}" unless
            actual["SELECT"] &&
            actual["INSERT"] &&
            !actual["TRUNCATE"] &&
            !actual["TRIGGER"]
        end
      end

      def create_function!
        connection.execute <<~SQL
          CREATE FUNCTION #{FUNCTION_NAME}()
          RETURNS trigger
          LANGUAGE plpgsql
          SECURITY INVOKER
          SET search_path = pg_catalog
          AS $function$
          BEGIN
            RAISE EXCEPTION
              USING
                ERRCODE = '55000',
                MESSAGE = 'HERGA append-only evidence protection',
                DETAIL = TG_TABLE_SCHEMA || '.' ||
                         TG_TABLE_NAME || ': ' || TG_OP;
          END;
          $function$
        SQL

        connection.execute <<~SQL
          REVOKE ALL ON FUNCTION #{FUNCTION_NAME}()
          FROM PUBLIC
        SQL
      end

      def create_triggers!
        TABLES.each do |table|
          verify_table!(table)
          connection.execute <<~SQL
            CREATE TRIGGER #{TRIGGER_NAME}
            BEFORE UPDATE OR DELETE OR TRUNCATE
            ON public.#{connection.quote_column_name(table)}
            FOR EACH STATEMENT
            EXECUTE FUNCTION #{FUNCTION_NAME}()
          SQL

          connection.execute <<~SQL
            ALTER TABLE public.#{connection.quote_column_name(table)}
            ENABLE ALWAYS TRIGGER #{TRIGGER_NAME}
          SQL

          connection.execute <<~SQL
            REVOKE UPDATE, DELETE
            ON TABLE public.#{connection.quote_column_name(table)}
            FROM #{connection.quote_column_name(runtime_role)}
          SQL
        end
      end

      def verify_function!
        function = connection.select_one(<<~SQL)
          SELECT
            pg_get_userbyid(p.proowner) AS owner,
            p.prosecdef AS security_definer,
            p.proconfig::text AS configuration,
            l.lanname AS language,
            p.prosrc AS body,
            EXISTS (
              SELECT 1
              FROM aclexplode(
                coalesce(
                  p.proacl,
                  acldefault('f', p.proowner)
                )
              ) a
              WHERE a.grantee = 0
                AND a.privilege_type = 'EXECUTE'
            ) AS public_execute
          FROM pg_proc p
          JOIN pg_language l
            ON l.oid = p.prolang
          WHERE p.oid =
            'public.herga_reject_evidence_mutation()'::regprocedure
        SQL

        raise "Invalid protection function" unless
          function &&
          function["owner"] == owner_role &&
          function["security_definer"] == false &&
          function["configuration"] == "{search_path=pg_catalog}" &&
          function["language"] == "plpgsql" &&
          function["public_execute"] == false

        expected_body = <<~BODY
          BEGIN
            RAISE EXCEPTION
              USING
                ERRCODE = '55000',
                MESSAGE = 'HERGA append-only evidence protection',
                DETAIL = TG_TABLE_SCHEMA || '.' ||
                         TG_TABLE_NAME || ': ' || TG_OP;
          END;
        BODY

        normalize = ->(value) {
          value.to_s.gsub(/\s+/, " ").strip
        }

        raise "Protection function body mismatch" unless
          normalize.call(function["body"]) ==
          normalize.call(expected_body)
      end

      def verify_trigger!(table)
        verify_table!(table)
        triggers = connection.select_all(<<~SQL).to_a
          SELECT
            t.tgname,
            t.tgenabled,
            t.tgtype::integer AS trigger_type,
            p.proname,
            n.nspname AS function_schema,
            t.tgnargs,
            t.tgqual IS NULL AS unconditional
          FROM pg_trigger t
          JOIN pg_proc p
            ON p.oid = t.tgfoid
          JOIN pg_namespace n
            ON n.oid = p.pronamespace
          WHERE t.tgrelid = #{connection.quote("public.#{table}")}::regclass
            AND NOT t.tgisinternal
        SQL

        raise "Unexpected trigger population: #{table}" unless
          triggers.length == 1

        trigger = triggers.first

        raise "Invalid trigger contract: #{table}" unless
          trigger["tgname"] == TRIGGER_NAME &&
          trigger["tgenabled"] == "A" &&
          trigger["trigger_type"].to_i == 58 &&
          trigger["proname"] == "herga_reject_evidence_mutation" &&
          trigger["function_schema"] == "public" &&
          trigger["tgnargs"].to_i.zero? &&
          trigger["unconditional"] == true
      end

      def verify_privileges!(table)
        expected = {
          "SELECT" => true,
          "INSERT" => true,
          "UPDATE" => false,
          "DELETE" => false,
          "TRUNCATE" => false,
          "TRIGGER" => false
        }

        raise "Invalid runtime privileges: #{table}" unless
          privileges(table) == expected
      end
    end
  end
end
