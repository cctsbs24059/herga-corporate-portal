from pathlib import Path
import hashlib,json,sys,os,re
w,app=map(Path,sys.argv[1:])
oids=json.loads((w/"private_database_oids.json").read_text())
assert set(oids)=={"herga_portal_isolated_test","herga_portal_isolated_queue_test"}
assert all(str(v).isdigit() for v in oids.values()) and len(set(oids.values()))==2
registry=[]
def save(rel,content,reason):
    p=app/rel
    original=p.read_bytes() if p.exists() else None
    if original is not None:
        q=w/"harness_original"/rel;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(original)
    p.parent.mkdir(parents=True,exist_ok=True)
    data=content.encode();p.write_bytes(data)
    q=w/"harness_overlay"/rel;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(data)
    registry.append({"path":rel,"reason":reason,
                     "original_sha256":hashlib.sha256(original).hexdigest() if original is not None else None,
                     "overlay_sha256":hashlib.sha256(data).hexdigest()})
def replace_once(s,anchor,replacement):
    assert s.count(anchor)==1, f"Unexpected test harness source contract: {anchor}"
    return s.replace(anchor,replacement)

socket=os.environ["WP1C_SOCKET"]
assert re.fullmatch(r"/tmp/herga-wp1c\.[A-Za-z0-9]+/socket", socket)
assert os.environ["WP1C_PORT"]=="55432"
db_config='''test:
  primary:
    adapter: postgresql
    encoding: unicode
    host: __PRIVATE_SOCKET__
    port: 55432
    database: herga_portal_isolated_test
    username: herga_portal_test_runner
    pool: 10
    connect_timeout: 5
    schema_dump: schema.rb
  queue:
    adapter: postgresql
    encoding: unicode
    host: __PRIVATE_SOCKET__
    port: 55432
    database: herga_portal_isolated_queue_test
    username: herga_portal_test_runner
    pool: 10
    connect_timeout: 5
    schema_dump: queue_schema.rb
'''.replace('__PRIVATE_SOCKET__',socket)
# Never archive an existing database configuration (it can contain secrets).
# Refuse a tracked production config rather than inspecting or copying it.
if (app/"config/database.yml").exists():
    (app/"config/database.yml").unlink()
save("config/database.yml",db_config,"Generated isolated test-only configuration; no remote connection settings")
(w/"private_database_config.sha256").write_text(hashlib.sha256(db_config.encode()).hexdigest()+"\n")
save("config/herga_test_database_guard.rb",r'''# WP1C only: equivalent, private-instance identity boundary.
require "json"
require "digest"

module HergaTestDatabaseGuard
  class VerificationError < StandardError; end
  UnsafeDatabase = VerificationError
  WORKSPACE = ENV.fetch("WP1C_WORKSPACE")
  DATABASES = JSON.parse(File.read(File.join(WORKSPACE,"private_database_oids.json"))).freeze
  HOST = ENV.fetch("WP1C_SOCKET")
  PORT = Integer(ENV.fetch("WP1C_PORT"))
  OWNER = "herga_portal_test_owner"
  ACCOUNT = "herga_portal_test_runner"
  CONFIGS = {"primary"=>"herga_portal_isolated_test","queue"=>"herga_portal_isolated_queue_test"}.freeze

  def self.verify!
    require File.join(WORKSPACE,"socket_runtime_guard")
    Wp1cSocketRuntimeGuard.verify!
    unless HOST.match?(%r{\A/tmp/herga-wp1c\.[A-Za-z0-9]+/socket\z}) &&
           File.socket?(File.join(HOST,".s.PGSQL.#{PORT}"))
      raise VerificationError, "Private Unix socket required"
    end
    raise VerificationError, "Test environment required" unless ENV["RAILS_ENV"] == "test" && ENV["RACK_ENV"] == "test"
    raise VerificationError, "Foreign database URL prohibited" if ENV.keys.any? { |key| key.end_with?("DATABASE_URL") }
    file = File.join(WORKSPACE,"isolated_app/config/database.yml")
    expected = File.read(File.join(WORKSPACE,"private_database_config.sha256")).strip
    raise VerificationError, "Private configuration changed" unless Digest::SHA256.file(file).hexdigest == expected
    unless defined?(Rails) && Rails.env.test? && Rails.root.realpath.to_s == File.realpath(File.join(WORKSPACE,"isolated_app"))
      raise VerificationError, "Wrong Rails environment or source root"
    end
    verify_configurations!
    true
  end

  # Verify resolved configuration before any guarded connection is used.
  # Unlike the frozen remote guard, the permitted endpoint is the unique local Unix socket.
  def self.verify_configurations!(configs = ActiveRecord::Base.configurations.configs_for(env_name: "test", include_hidden: true))
    unless configs.map(&:name).sort == CONFIGS.keys.sort
      raise VerificationError, "Unexpected database configuration population"
    end
    configs.each do |config|
      values = config.configuration_hash
      allowed = %i[adapter encoding host port database username pool connect_timeout schema_dump]
      unless (values.keys - allowed).empty? &&
             values[:host] == HOST && values[:port].to_i == PORT &&
             values[:database] == CONFIGS.fetch(config.name) && values[:username] == ACCOUNT &&
             values[:adapter] == "postgresql" && values[:encoding] == "unicode" &&
             values[:connect_timeout].to_i == 5 && values[:pool].to_i == 10 &&
             values[:schema_dump] == (config.name == "primary" ? "schema.rb" : "queue_schema.rb")
        raise VerificationError, "Unexpected private database configuration: #{config.name}"
      end
    end
    true
  end

  def self.verify_connection!(connection, expected_database)
    verify!
    unless DATABASES.key?(expected_database) && connection.raw_connection.host == HOST &&
           connection.raw_connection.port.to_i == PORT
      raise VerificationError, "Unexpected connection endpoint"
    end
    identity = connection.select_one(<<~SQL)
      SELECT current_database() database, current_user account, session_user session_account,
             d.oid::text oid, pg_get_userbyid(d.datdba) owner,
             host(inet_server_addr()) server, inet_server_port() server_port,
             current_setting('port')::integer port,
             current_setting('unix_socket_directories') socket_directory,
             current_setting('listen_addresses') listen_addresses,
             current_setting('session_replication_role') replication_role
      FROM pg_database d WHERE d.datname=current_database()
    SQL
    unless identity["database"] == expected_database &&
           identity["oid"] == DATABASES.fetch(expected_database) &&
           identity["owner"] == OWNER && identity["account"] == ACCOUNT &&
           identity["session_account"] == ACCOUNT && identity["server"].nil? && identity["server_port"].nil? &&
           identity["socket_directory"] == HOST && identity["listen_addresses"] == "" &&
           identity["port"].to_i == PORT && identity["replication_role"] == "origin" &&
           connection.raw_connection.host == HOST && connection.raw_connection.port.to_i == PORT
      raise VerificationError, "Private database identity mismatch"
    end
    authority = connection.select_one(<<~SQL)
      SELECT r.rolsuper,r.rolcreatedb,r.rolcreaterole,r.rolreplication,r.rolbypassrls,
             pg_has_role(current_user,'herga_portal_test_owner','MEMBER') owner_membership,
             pg_has_role(current_user,'pg_read_all_settings','USAGE') configuration_read,
             has_parameter_privilege(current_user,'session_replication_role','SET') replication_role_set,
             has_parameter_privilege(current_user,'unix_socket_directories','ALTER SYSTEM') socket_alter_system,
             has_parameter_privilege(current_user,'listen_addresses','ALTER SYSTEM') listen_alter_system,
             has_database_privilege(current_user,current_database(),'CREATE') database_create,
             has_schema_privilege(current_user,'public','CREATE') schema_create,
             has_table_privilege(current_user,'pg_catalog.pg_constraint','UPDATE') catalogue_update,
             has_table_privilege(current_user,'schema_migrations','UPDATE') migration_metadata_update,
             has_table_privilege(current_user,'ar_internal_metadata','UPDATE') internal_metadata_update,
             EXISTS(SELECT 1 FROM pg_database WHERE datname IN ('herga_portal_development','herga_portal_development_queue','herga_portal_production','herga_portal_production_queue')) operational_database_present
      FROM pg_roles r WHERE rolname=current_user
    SQL
    unless authority && authority.delete("configuration_read")==true &&
           authority.values.all? { |v| v == false }
      raise VerificationError, "Private runner has unexpected database authority"
    end
    puts "Verified restricted private database: #{expected_database} oid=#{identity['oid']} host=#{HOST}:#{PORT}"
    true
  end

  def self.verify_connections!
    verify!
    verify_connection!(ApplicationRecord.connection, CONFIGS.fetch("primary"))
    verify_connection!(SolidQueue::Job.connection, CONFIGS.fetch("queue"))
    true
  end
end
''',"Private-instance guard; checks effective configuration before connection, actual OID/role/owner/host/port, inherited socket restriction and restricted privileges")
# Rails loads the original initializer after config-level guard definitions. In
# WP1C.3 that reopened the module and restored the old remote-only verify!.
# Preserve the original and make the isolated boot hook use the same strong guard.
guard_rel="config/initializers/herga_test_database_guard.rb"
contract=json.loads((w/"private_guard_source_contract.json").read_text())
assert hashlib.sha256((app/guard_rel).read_bytes()).hexdigest()==contract["initializer_sha256"]
assert hashlib.sha256((app/contract["security_module"]).read_bytes()).hexdigest()==contract["security_module_sha256"]
save(guard_rel,r'''# WP1C.5 ONLY: disposable source copy, never deploy this initializer.
require Rails.root.join("config/herga_test_database_guard").to_s

Rails.application.config.after_initialize do
  # The same verifier must govern the initializer, runner and test_helper.
  HergaTestDatabaseGuard.verify!
  puts "Private Rails boot configuration guard: PASS"
end
''',"Retain boot-time fail-closed guard using isolated contract rather than redefining methods with the remote endpoint")
save("config/herga_test_schema_freshness.rb",r'''# WP1C only: validate local primary and queue migration metadata.
require "json"
module HergaTestSchemaFreshness
  def self.verify!
    HergaTestDatabaseGuard.verify_connections!
    expected = JSON.parse(File.read(File.join(ENV.fetch("WP1C_WORKSPACE"),"schema_versions.json")))
    {"primary"=>ApplicationRecord.connection,"queue"=>SolidQueue::Job.connection}.each do |name,conn|
      actual = conn.select_values("SELECT version FROM schema_migrations ORDER BY version").map(&:to_s).sort
      raise "Private #{name} schema migration version mismatch" unless actual == expected.fetch(name).sort
      environment = conn.select_value("SELECT value FROM ar_internal_metadata WHERE key='environment'")
      raise "Private #{name} metadata environment mismatch" unless environment == "test"
    end
    raise "Automatic schema maintenance prohibited" unless ActiveRecord.maintain_test_schema == false
    raise "Privileged fixture verification prohibited" unless ActiveRecord.verify_foreign_keys_for_fixtures == false
    conn=ApplicationRecord.connection
    {"infrastructure_assets"=>%w[availability_monitoring_override availability_policy_changed_at],
     "infrastructure_connectivity_results"=>%w[availability_eligible],
     "infrastructure_monitoring_runs"=>%w[skipped_assets],
     "infrastructure_notifications"=>%w[policy_suppressed_at policy_suppression_reason],
     "infrastructure_availability_policy_changes"=>%w[previous_override new_override reason]}.each do |table,columns|
      columns.each { |column| raise "Missing private schema column #{table}.#{column}" unless conn.column_exists?(table,column) }
    end
    puts "Private schema freshness: PASS"
    true
  end
end
''',"Private schema freshness guard using actual migration versions and columns")
fixture_path="test/support/herga_fixture_integrity.rb"
fixture=(app/fixture_path).read_text()
fixture=replace_once(fixture,'"herga_portal_isolated_test" => "337320"',f'"herga_portal_isolated_test" => "{oids["herga_portal_isolated_test"]}"')
fixture=replace_once(fixture,'"herga_portal_isolated_queue_test" => "332454"',f'"herga_portal_isolated_queue_test" => "{oids["herga_portal_isolated_queue_test"]}"')
fixture=replace_once(fixture,'identity.fetch("server_host") == "10.1.10.7"','identity.fetch("server_host").nil? && adapter.raw_connection.host == HergaTestDatabaseGuard::HOST')
fixture=replace_once(fixture,'identity.fetch("server_port").to_i == 5432','identity.fetch("server_port").nil? && adapter.raw_connection.port.to_i == HergaTestDatabaseGuard::PORT')
fixture=replace_once(fixture,'    authority = adapter.select_one(<<~SQL)','    HergaTestDatabaseGuard.verify_connection!(adapter, identity.fetch("database"))\n\n    authority = adapter.select_one(<<~SQL)')
save(fixture_path,fixture,"Fixture guard identity substitution only; original authority and foreign-key checks unchanged")
# Do not edit the application GovernanceTransactionalAssurance source. Substitute
# only its identity constants within the verified, isolated test Ruby process.
save("test/support/wp1c_governance_identity.rb",r'''# WP1C process-local identity adaptation, never loaded in the live application.
HergaTestDatabaseGuard.verify!
HergaTestDatabaseGuard.verify_connections!
klass = GovernanceTransactionalAssurance
{
  PRIMARY_OID: Integer(HergaTestDatabaseGuard::DATABASES.fetch("herga_portal_isolated_test")),
  SERVER: nil, # inet_server_addr() returns SQL NULL for a Unix-domain socket.
  PORT: 0 # inet_server_port() is SQL NULL; original predicate calls .to_i.
}.each do |name,value|
  klass.send(:remove_const,name)
  klass.const_set(name,value)
end
module Wp1cPrivateGovernanceSocketIdentity
  private
  def verify_primary!(connection)
    HergaTestDatabaseGuard.verify_connection!(connection, "herga_portal_isolated_test")
    super
  end
end
klass.singleton_class.prepend(Wp1cPrivateGovernanceSocketIdentity)
''',"Private test-process identity adaptation; independently require actual private Unix socket and unchanged governance verification logic")
helper=(app/"test/test_helper.rb").read_text()
helper=replace_once(helper,'require_relative "../config/environment"',
    'require_relative "../config/herga_test_database_guard"\nrequire_relative "../config/environment"')
helper=replace_once(helper,"HergaTestSchemaFreshness.verify!",
    'HergaTestSchemaFreshness.verify!\nrequire_relative "support/wp1c_governance_identity"')
save("test/test_helper.rb",helper,"Load private guards and process-local identity; preserve real fixture integrity installation")

(w/"test_harness_register.json").write_text(json.dumps(registry,indent=2)+"\n")
print("CI disposable test guard overlays:",len(registry))
