# frozen_string_literal: true

require "minitest/autorun"

require_relative "../../app/services/governance_environment_policy"

class GovernanceEnvironmentPolicyTest < Minitest::Test
  def permitted(environment, value = nil)
    GovernanceEnvironmentPolicy.permitted?(
      environment: environment,
      production_enabled: value
    )
  end

  def test_development_is_permitted
    assert permitted("development")
  end

  def test_development_remains_permitted_when_flag_is_false
    assert permitted("development", "false")
  end

  def test_production_requires_explicit_enablement
    refute permitted("production")
  end

  def test_production_accepts_exact_true_value
    assert permitted("production", "true")
  end

  def test_production_rejects_false
    refute permitted("production", "false")
  end

  def test_production_rejects_empty_value
    refute permitted("production", "")
  end

  def test_production_rejects_ambiguous_values
    [ "1", "yes", "TRUE", "True", " true", "true " ].each do |value|
      refute permitted("production", value)
    end
  end

  def test_production_rejects_non_string_true
    refute permitted("production", true)
  end

  def test_test_environment_remains_restricted
    refute permitted("test")
    refute permitted("test", "true")
  end

  def test_unknown_environment_remains_restricted
    refute permitted("staging", "true")
    refute permitted("custom", "true")
  end

  def test_missing_environment_is_rejected
    refute permitted(nil, "true")
  end
end
