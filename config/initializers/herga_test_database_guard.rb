require Rails.root.join("config/herga_database_security").to_s

module HergaTestDatabaseGuard
  class UnsafeDatabase < StandardError; end

  def self.verify!
    return true unless Rails.env.test?

    HergaDatabaseSecurity.verify_configuration!("test")
  end

  def self.verify_connections!
    return true unless Rails.env.test?

    verify!

    require "pg"

    expected = HergaDatabaseSecurity::DATABASES.fetch("test")
    role = HergaDatabaseSecurity::ROLES.fetch("test")

    configurations =
      ActiveRecord::Base.configurations.configs_for(
        env_name: "test",
        include_hidden: true
      )

    configurations.each do |configuration|
      connection = nil

      begin
        connection = PG.connect(
          host: HergaDatabaseSecurity::HOST,
          port: HergaDatabaseSecurity::PORT,
          dbname: expected.fetch(configuration.name),
          user: role,
          password: HergaDatabaseSecurity.password("test"),
          connect_timeout: 5,
          options: "-c statement_timeout=5000"
        )

        row = connection.exec(<<~SQL).first
          SELECT current_database() AS database,
                 current_user AS current_account,
                 session_user AS session_account,
                 host(inet_server_addr()) AS server_address,
                 inet_server_port() AS server_port,
                 r.rolsuper AS superuser,
                 r.rolcreatedb AS create_database,
                 r.rolcreaterole AS create_role,
                 r.rolreplication AS replication,
                 r.rolbypassrls AS bypass_rls,
                 has_database_privilege(
                   current_user,
                   'herga_portal_development',
                   'CONNECT'
                 ) AS operational_primary_access,
                 has_database_privilege(
                   current_user,
                   'herga_portal_development_queue',
                   'CONNECT'
                 ) AS operational_queue_access
          FROM pg_roles r
          WHERE r.rolname = current_user
        SQL

        unless row &&
               row["database"] == expected.fetch(configuration.name) &&
               row["current_account"] == role &&
               row["session_account"] == role &&
               row["server_address"] == HergaDatabaseSecurity::HOST &&
               row["server_port"].to_i == HergaDatabaseSecurity::PORT &&
               %w[
                 superuser
                 create_database
                 create_role
                 replication
                 bypass_rls
                 operational_primary_access
                 operational_queue_access
               ].all? { |key| row[key] == "f" }
          raise UnsafeDatabase,
                "Unsafe test database identity: #{configuration.name}"
        end

      rescue PG::Error
        raise UnsafeDatabase,
              "Test database connection verification failed: #{configuration.name}"
      ensure
        connection&.close
      end
    end

    true
  end
end

Rails.application.config.after_initialize do
  HergaTestDatabaseGuard.verify!
end
