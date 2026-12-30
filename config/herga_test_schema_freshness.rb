# frozen_string_literal: true

module HergaTestSchemaFreshness
  class VerificationError < StandardError; end

  CONTRACT = {
    "primary" => {
      database: "herga_portal_isolated_test",
      migrations: "db/migrate",
      tables: 150,
      sequences: 148,
      oid: "337320"
    }.freeze,
    "queue" => {
      database: "herga_portal_isolated_queue_test",
      migrations: "db/queue_migrate",
      tables: 15,
      sequences: 13,
      oid: "332454"
    }.freeze
  }.freeze

  EXPECTED_ACCOUNT = "herga_portal_test_runner"
  EXPECTED_OWNER = "herga_portal_test_owner"

  def self.require_condition!(condition, message)
    raise VerificationError, message unless condition
  end

  def self.expected_versions(directory)
    paths = Dir.glob(
      Rails.root.join(directory, "[0-9]*_*.rb").to_s
    )

    versions = paths.map do |path|
      File.basename(path).split("_", 2).first
    end

    require_condition!(
      versions.uniq.size == versions.size,
      "Duplicate migration versions in #{directory}"
    )

    if directory == "db/queue_migrate" && versions.empty?
      schema = Rails.root.join("db/queue_schema.rb").read

      match = schema.match(
        /ActiveRecord::Schema(?:\[[^\]]+\])?\.define\s*\(\s*version:\s*([0-9_]+)/
      )

      require_condition!(
        match,
        "Queue schema version declaration missing"
      )

      version = match[1].delete("_")

      require_condition!(
        version == "1",
        "Unapproved queue schema baseline version"
      )

      return [ version ]
    end

    require_condition!(
      versions.any?,
      "No migration sources found for #{directory}"
    )

    versions.sort
  end

  def self.verify!
    require_condition!(
      Rails.env.test?,
      "Schema freshness verification requires test environment"
    )

    require_condition!(
      Rails.application.config.active_record.maintain_test_schema == false,
      "Automatic test schema maintenance must remain disabled"
    )

    configurations =
      ActiveRecord::Base.configurations.configs_for(
        env_name: "test"
      )

    require_condition!(
      configurations.map(&:name).sort == CONTRACT.keys.sort,
      "Unexpected test database configuration set"
    )

    results = configurations.map do |configuration|
      expected = CONTRACT.fetch(configuration.name)
      settings = configuration.configuration_hash

      connection = PG.connect(
        host: settings.fetch(:host),
        port: settings.fetch(:port, 5432),
        dbname: settings.fetch(:database),
        user: settings.fetch(:username),
        password: settings.fetch(:password),
        connect_timeout: 5
      )

      begin
        connection.exec("BEGIN READ ONLY")

        identity = connection.exec(<<~SQL).first
          SELECT current_database() AS database,
                 current_user AS account,
                 session_user AS session_account,
                 d.oid::text AS database_oid,
                 pg_get_userbyid(d.datdba) AS owner
          FROM pg_database d
          WHERE d.datname = current_database()
        SQL

        require_condition!(
          identity.fetch("database") == expected.fetch(:database),
          "Unexpected database identity"
        )

        require_condition!(
          identity.fetch("database_oid") == expected.fetch(:oid),
          "Unexpected isolated database OID"
        )

        require_condition!(
          identity.fetch("account") == EXPECTED_ACCOUNT &&
          identity.fetch("session_account") == EXPECTED_ACCOUNT,
          "Unexpected test execution account"
        )

        require_condition!(
          identity.fetch("owner") == EXPECTED_OWNER,
          "Unexpected database owner"
        )

        inventory = connection.exec(<<~SQL).first
          SELECT
            count(*) FILTER (
              WHERE c.relkind IN ('r', 'p')
            ) AS tables,
            count(*) FILTER (
              WHERE c.relkind = 'S'
            ) AS sequences,
            count(*) FILTER (
              WHERE pg_get_userbyid(c.relowner)
                    <> 'herga_portal_test_owner'
            ) AS unexpected_owners
          FROM pg_class c
          JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = 'public'
            AND c.relkind IN ('r', 'p', 'S')
        SQL

        require_condition!(
          inventory.fetch("tables").to_i == expected.fetch(:tables),
          "Unexpected table inventory"
        )

        require_condition!(
          inventory.fetch("sequences").to_i ==
            expected.fetch(:sequences),
          "Unexpected sequence inventory"
        )

        require_condition!(
          inventory.fetch("unexpected_owners").to_i.zero?,
          "Unexpected database object ownership"
        )

        actual = connection.exec(
          "SELECT version FROM public.schema_migrations ORDER BY version"
        ).map { |row| row.fetch("version") }.sort

        required = expected_versions(expected.fetch(:migrations))

        missing = required - actual
        unexpected = actual - required

        require_condition!(
          missing.empty? && unexpected.empty?,
          "#{configuration.name} migration metadata mismatch: " \
          "missing=#{missing.join(',')} " \
          "unexpected=#{unexpected.join(',')}"
        )

        metadata = connection.exec(<<~SQL).to_a
          SELECT key, value
          FROM public.ar_internal_metadata
          WHERE key = 'environment'
        SQL

        require_condition!(
          metadata.size == 1 &&
            metadata.first.fetch("value") == "test",
          "Unexpected Rails internal environment metadata"
        )

        {
          connection: configuration.name,
          database: identity.fetch("database"),
          database_oid: identity.fetch("database_oid"),
          account: identity.fetch("account"),
          owner: identity.fetch("owner"),
          tables: inventory.fetch("tables").to_i,
          sequences: inventory.fetch("sequences").to_i,
          migration_versions: actual.size,
          missing_versions: missing,
          unexpected_versions: unexpected,
          schema_freshness: "Verified"
        }
      ensure
        begin
          connection.exec("ROLLBACK")
        ensure
          connection.close
        end
      end
    end

    results
  end
end
