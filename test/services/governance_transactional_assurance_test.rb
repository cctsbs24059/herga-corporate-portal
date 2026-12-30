# frozen_string_literal: true

require "test_helper"
require "securerandom"

class GovernanceTransactionalAssuranceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "ordinary test execution remains denied" do
    refute GovernanceEnvironmentPolicy.allowed?
    refute GovernanceTransactionalAssurance.active?
  end

  test "production enablement does not enable test governance" do
    key = GovernanceEnvironmentPolicy::ENABLEMENT_KEY
    original = ENV[key]

    begin
      ENV[key] = "true"
      refute GovernanceEnvironmentPolicy.allowed?
    ensure
      if original.nil?
        ENV.delete(key)
      else
        ENV[key] = original
      end
    end
  end

  test "controlled assurance permits eligibility only within context" do
    refute GovernanceEnvironmentPolicy.allowed?

    result = GovernanceTransactionalAssurance.run do
      assert GovernanceTransactionalAssurance.active?
      assert GovernanceEnvironmentPolicy.allowed?
      assert ApplicationRecord.connection.transaction_open?

      :completed
    end

    assert_equal :completed, result

    refute GovernanceTransactionalAssurance.active?
    refute GovernanceEnvironmentPolicy.allowed?
  end

  test "controlled assurance rolls back actual database inserts" do
    username = "wp5h3d_#{SecureRandom.hex(10)}"

    refute User.exists?(username: username)

    GovernanceTransactionalAssurance.run do
      user = User.create!(username: username)

      assert user.persisted?
      assert User.exists?(username: username)
      assert GovernanceEnvironmentPolicy.allowed?
    end

    refute User.exists?(username: username)
    refute GovernanceEnvironmentPolicy.allowed?
  end

  test "exception clears assurance context and rolls back records" do
    username = "wp5h3d_error_#{SecureRandom.hex(10)}"

    assert_raises(RuntimeError) do
      GovernanceTransactionalAssurance.run do
        User.create!(username: username)

        assert GovernanceEnvironmentPolicy.allowed?

        raise "Synthetic acceptance exception"
      end
    end

    refute User.exists?(username: username)
    refute GovernanceEnvironmentPolicy.allowed?
  end

  test "existing transaction cannot establish assurance context" do
    ApplicationRecord.transaction do
      assert_raises(
        GovernanceTransactionalAssurance::VerificationError
      ) do
        GovernanceTransactionalAssurance.run do
          flunk "Unexpected assurance activation"
        end
      end

      refute GovernanceEnvironmentPolicy.allowed?

      raise ActiveRecord::Rollback
    end
  end

  test "nested assurance contexts are rejected" do
    GovernanceTransactionalAssurance.run do
      assert_raises(
        GovernanceTransactionalAssurance::VerificationError
      ) do
        GovernanceTransactionalAssurance.run do
          flunk "Unexpected nested activation"
        end
      end

      assert GovernanceEnvironmentPolicy.allowed?
    end

    refute GovernanceEnvironmentPolicy.allowed?
  end

  test "pure environment policy retains existing restrictions" do
    assert GovernanceEnvironmentPolicy.permitted?(
      environment: "development"
    )

    refute GovernanceEnvironmentPolicy.permitted?(
      environment: "production"
    )

    assert GovernanceEnvironmentPolicy.permitted?(
      environment: "production",
      production_enabled: "true"
    )

    refute GovernanceEnvironmentPolicy.permitted?(
      environment: "test",
      production_enabled: "true"
    )

    refute GovernanceEnvironmentPolicy.permitted?(
      environment: "staging",
      production_enabled: "true"
    )
  end
end
