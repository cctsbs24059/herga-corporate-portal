class ProtectEnterpriseEvidenceIntegrity < ActiveRecord::Migration[8.1]
  TABLES = %w[
    cmdb_governance_events
    cmdb_lifecycle_events
    cmdb_reconciliation_events
    cmdb_resource_evidence_executions
    cmdb_resource_evidence_observations
    enterprise_collection_executions
    enterprise_telemetry_samples
    enterprise_monitoring_events
    enterprise_operational_events
  ].freeze

  FUNCTION_NAME =
    "public.herga_reject_evidence_mutation".freeze

  TRIGGER_NAME =
    "herga_evidence_append_only".freeze

  RUNTIME_ROLE =
    "herga_portal_runtime".freeze

  def up
    verify_operational_database!

    execute "SET LOCAL lock_timeout = '5s'"
    execute "SET LOCAL statement_timeout = '60s'"

    TABLES.sort.each do |table|
      execute <<~SQL
        LOCK TABLE public.#{table}
        IN ACCESS EXCLUSIVE MODE
      SQL
    end

    TABLES.each do |table|
      verify_original_contract!(table)
    end

    execute <<~SQL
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

    execute <<~SQL
      REVOKE ALL ON FUNCTION #{FUNCTION_NAME}()
      FROM PUBLIC
    SQL

    TABLES.each do |table|
      execute <<~SQL
        CREATE TRIGGER #{TRIGGER_NAME}
        BEFORE UPDATE OR DELETE OR TRUNCATE
        ON public.#{table}
        FOR EACH STATEMENT
        EXECUTE FUNCTION #{FUNCTION_NAME}()
      SQL

      execute <<~SQL
        ALTER TABLE public.#{table}
        ENABLE ALWAYS TRIGGER #{TRIGGER_NAME}
      SQL

      execute <<~SQL
        REVOKE UPDATE, DELETE
        ON TABLE public.#{table}
        FROM #{RUNTIME_ROLE}
      SQL

      verify_protected_contract!(table)
    end
  end

  def down
    verify_operational_database!

    execute "SET LOCAL lock_timeout = '5s'"
    execute "SET LOCAL statement_timeout = '60s'"

    TABLES.sort.each do |table|
      execute <<~SQL
        LOCK TABLE public.#{table}
        IN ACCESS EXCLUSIVE MODE
      SQL
    end

    TABLES.each do |table|
      verify_protected_contract!(table)

      execute <<~SQL
        DROP TRIGGER #{TRIGGER_NAME}
        ON public.#{table}
      SQL

      execute <<~SQL
        GRANT UPDATE, DELETE
        ON TABLE public.#{table}
        TO #{RUNTIME_ROLE}
      SQL
    end

    execute <<~SQL
      DROP FUNCTION #{FUNCTION_NAME}()
    SQL
  end

  private

  def verify_operational_database!
    identity = connection.select_one(<<~SQL)
      SELECT
        current_database() AS database,
        current_user AS account,
        session_user AS session_account
    SQL

    unless identity["database"] ==
             "herga_portal_development" &&
           identity["account"] ==
             "herga_portal_migrator" &&
           identity["session_account"] ==
             "herga_portal_migrator"

      raise "Evidence migration requires the approved " \
            "development migration identity"
    end
  end

  def verify_original_contract!(table)
    metadata = connection.select_one(<<~SQL)
      SELECT
        pg_get_userbyid(c.relowner) AS owner,
        c.relkind,
        has_table_privilege(
          '#{RUNTIME_ROLE}', c.oid, 'SELECT'
        ) AS can_select,
        has_table_privilege(
          '#{RUNTIME_ROLE}', c.oid, 'INSERT'
        ) AS can_insert,
        has_table_privilege(
          '#{RUNTIME_ROLE}', c.oid, 'UPDATE'
        ) AS can_update,
        has_table_privilege(
          '#{RUNTIME_ROLE}', c.oid, 'DELETE'
        ) AS can_delete,
        has_table_privilege(
          '#{RUNTIME_ROLE}', c.oid, 'TRUNCATE'
        ) AS can_truncate
      FROM pg_class c
      WHERE c.oid = 'public.#{table}'::regclass
    SQL

    unless metadata &&
           metadata["owner"] == "herga_portal_migrator" &&
           metadata["relkind"] == "r" &&
           metadata["can_select"] &&
           metadata["can_insert"] &&
           metadata["can_update"] &&
           metadata["can_delete"] &&
           !metadata["can_truncate"]

      raise "Original evidence contract changed: #{table}"
    end

    triggers = connection.select_value(<<~SQL).to_i
      SELECT count(*)
      FROM pg_trigger
      WHERE tgrelid = 'public.#{table}'::regclass
        AND NOT tgisinternal
    SQL

    raise "Unexpected trigger: #{table}" unless triggers.zero?
  end

  def verify_protected_contract!(table)
    result = connection.select_one(<<~SQL)
      SELECT
        has_table_privilege(
          '#{RUNTIME_ROLE}',
          'public.#{table}', 'SELECT'
        ) AS can_select,
        has_table_privilege(
          '#{RUNTIME_ROLE}',
          'public.#{table}', 'INSERT'
        ) AS can_insert,
        has_table_privilege(
          '#{RUNTIME_ROLE}',
          'public.#{table}', 'UPDATE'
        ) AS can_update,
        has_table_privilege(
          '#{RUNTIME_ROLE}',
          'public.#{table}', 'DELETE'
        ) AS can_delete,
        has_table_privilege(
          '#{RUNTIME_ROLE}',
          'public.#{table}', 'TRUNCATE'
        ) AS can_truncate,
        EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgrelid = 'public.#{table}'::regclass
            AND tgname = '#{TRIGGER_NAME}'
            AND tgenabled = 'A'
            AND NOT tgisinternal
        ) AS trigger_enabled
    SQL

    unless result["can_select"] &&
           result["can_insert"] &&
           !result["can_update"] &&
           !result["can_delete"] &&
           !result["can_truncate"] &&
           result["trigger_enabled"]

      raise "Evidence protection verification failed: #{table}"
    end
  end
end
