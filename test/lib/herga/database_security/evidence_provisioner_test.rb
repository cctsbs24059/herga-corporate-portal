require "minitest/autorun"

require File.expand_path("../../../../lib/herga/database_security/evidence_provisioner", __dir__)

class EvidenceProvisionerSafetyTest < Minitest::Test
  Provisioner = Herga::DatabaseSecurity::EvidenceProvisioner

  class ForbiddenConnection
    def method_missing(name, *)
      raise "Unexpected database operation: #{name}"
    end
  end

  class WrongIdentityConnection
    attr_reader :calls

    def initialize
      @calls = []
    end

    def select_one(sql)
      @calls << sql

      {
        "database" => "herga_portal_development",
        "current_role" => "herga_portal_migrator",
        "session_role" => "herga_portal_migrator"
      }
    end

    def transaction(*)
      raise "Transaction must not begin"
    end
  end

  def build(**overrides)
    arguments = {
      connection: ForbiddenConnection.new,
      database: "herga_portal_reconstruction_wp4p5c2b",
      owner_role: "herga_reconstruction_owner_wp4p5c2b",
      runtime_role: "herga_reconstruction_runtime_wp4p5c2b"
    }.merge(overrides)

    Provisioner.new(**arguments)
  end

  def test_operational_primary_rejected
    error = assert_raises(RuntimeError) do
      build(database: "herga_portal_development")
    end

    assert_match(/Unsafe reconstruction database/, error.message)
  end

  def test_operational_queue_rejected
    assert_raises(RuntimeError) do
      build(database: "herga_portal_development_queue")
    end
  end

  def test_accepted_primary_test_database_rejected
    assert_raises(RuntimeError) do
      build(database: "herga_portal_isolated_test")
    end
  end

  def test_accepted_queue_test_database_rejected
    assert_raises(RuntimeError) do
      build(database: "herga_portal_isolated_queue_test")
    end
  end

  def test_operational_owner_rejected
    assert_raises(RuntimeError) do
      build(owner_role: "herga_portal_migrator")
    end
  end

  def test_operational_runtime_rejected
    assert_raises(RuntimeError) do
      build(runtime_role: "herga_portal_runtime")
    end
  end

  def test_superuser_rejected
    assert_raises(RuntimeError) do
      build(owner_role: "postgres")
    end
  end

  def test_sql_injection_identifier_rejected
    assert_raises(RuntimeError) do
      build(database: "herga_portal_reconstruction_x;DROP")
    end
  end

  def test_valid_disposable_scope_accepted
    assert_instance_of Provisioner, build
  end

  def test_exact_protected_table_population
    assert_equal 9, Provisioner::TABLES.length
    assert_equal 9, Provisioner::TABLES.uniq.length
    assert Provisioner::TABLES.frozen?
  end

  def test_actual_identity_checked_before_transaction
    connection = WrongIdentityConnection.new

    provisioner = build(connection: connection)

    error = assert_raises(RuntimeError) do
      provisioner.provision!
    end

    assert_match(/Reconstruction identity mismatch/, error.message)
    assert_equal 1, connection.calls.length
  end
end
