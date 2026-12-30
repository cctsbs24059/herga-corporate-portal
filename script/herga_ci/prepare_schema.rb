# This program deliberately does not require the Rails application.
require "active_record"
require "active_support/all"
require "json"
require "logger"

CANDIDATE = 20261219210000
HOST = ENV.fetch("WP1C_SOCKET")
PORT = Integer(ENV.fetch("WP1C_PORT"))
OWNER = "herga_portal_test_owner"
EXPECTED = JSON.parse(File.read(File.join(ENV.fetch("WP1C_WORKSPACE"), "private_database_oids.json")))
require File.join(ENV.fetch("WP1C_WORKSPACE"), "socket_runtime_guard")
Wp1cSocketRuntimeGuard.verify!
abort "Private socket missing or invalid" unless HOST.match?(%r{\A/tmp/herga-wp1c\.[A-Za-z0-9]+/socket\z}) &&
  File.socket?(File.join(HOST, ".s.PGSQL.#{PORT}"))
ActiveRecord::Migration.verbose = true

def connect!(database)
  ActiveRecord::Base.establish_connection(adapter: "postgresql", host: HOST, port: PORT,
    database: database, username: OWNER, connect_timeout: 5)
  conn = ActiveRecord::Base.connection
  identity = conn.select_one(<<~SQL)
    SELECT current_database() database, current_user account, session_user session_account,
           d.oid::text oid, pg_get_userbyid(d.datdba) owner,
           host(inet_server_addr()) server, inet_server_port() server_port,
           current_setting('port')::integer port,
           current_setting('unix_socket_directories') socket_directory,
           current_setting('listen_addresses') listen_addresses
    FROM pg_database d WHERE d.datname=current_database()
  SQL
  unless identity["database"] == database && identity["oid"] == EXPECTED.fetch(database) &&
         identity["account"] == OWNER && identity["session_account"] == OWNER &&
         identity["owner"] == OWNER && identity["server"].nil? && identity["server_port"].nil? &&
         identity["socket_directory"] == HOST && identity["listen_addresses"] == "" &&
         identity["port"].to_i == PORT &&
         conn.raw_connection.host == HOST && conn.raw_connection.port.to_i == PORT
    abort "BLOCKING: private migration connection identity mismatch"
  end
  auth = conn.select_one(<<~SQL)
    SELECT r.rolsuper,r.rolcreatedb,r.rolcreaterole,r.rolreplication,r.rolbypassrls,
           pg_has_role(current_user,'pg_read_all_settings','USAGE') configuration_read,
           has_parameter_privilege(current_user,'session_replication_role','SET') replication_role_set,
           has_parameter_privilege(current_user,'unix_socket_directories','ALTER SYSTEM') socket_alter_system
    FROM pg_roles r WHERE r.rolname=current_user
  SQL
  abort "Private owner settings authority mismatch" unless auth &&
    auth.delete("configuration_read")==true && auth.values.all? { |v| v == false }
  puts "Private owner identity: #{identity.inspect}"
  conn
end

def versions(conn)
  conn.select_values("SELECT version FROM schema_migrations ORDER BY version").map(&:to_s).sort
end

def metadata!(pool)
  pool.internal_metadata.create_table_and_set_flags("test")
end

expected = Dir.glob("db/migrate/[0-9]*_*.rb").map { |file| File.basename(file).split("_").first }.sort
abort "Unexpected candidate migration versions" unless expected.uniq == expected && expected.last.to_i == CANDIDATE
primary = connect!("herga_portal_isolated_test")
pool = ActiveRecord::Base.connection_pool
load "db/schema.rb"
metadata!(pool)
abort "Candidate primary schema versions differ" unless versions(primary)==expected
abort "Candidate availability schema missing" unless primary.table_exists?("infrastructure_availability_policy_changes") && primary.column_exists?("infrastructure_assets", "availability_monitoring_override")
ActiveRecord::Base.connection_pool.disconnect!
queue = connect!("herga_portal_isolated_queue_test")
queue_pool = ActiveRecord::Base.connection_pool
load "db/queue_schema.rb"
metadata!(queue_pool)
abort "Queue schema absent" unless queue.table_exists?("solid_queue_jobs")
queue_versions = versions(queue)
puts "Queue schema established, without executing connectivity or notification jobs."
File.write(File.join(ENV.fetch("WP1C_WORKSPACE"), "schema_versions.json"),
  JSON.pretty_generate({ "primary"=>expected, "queue"=>queue_versions })+"\n")
ActiveRecord::Base.connection_pool.disconnect!
