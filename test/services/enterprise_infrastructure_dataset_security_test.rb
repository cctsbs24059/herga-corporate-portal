# frozen_string_literal: true

require_relative "../../config/environment"
require "minitest/autorun"

class EnterpriseInfrastructureDatasetSecurityTest < Minitest::Test
  Controller = EnterpriseInfrastructureController

  def controller_with_params(values)
    controller = Controller.new

    controller.define_singleton_method(:params) do
      ActionController::Parameters.new(values)
    end

    controller
  end

  def test_inventory_model_allowlist
    expected = {
      "services" => InfrastructureServiceInstance,
      "topology" => InfrastructureTopologyResource,
      "configurations" => InfrastructureConfigurationResource
    }

    actual = Controller::DATASETS.transform_values do |definition|
      definition.fetch(:model)
    end

    assert_equal expected, actual
  end

  def test_discovery_model_allowlist
    expected = {
      "services" => InfrastructureServiceDiscoveryRun,
      "topology" => InfrastructureTopologyRun,
      "configurations" => InfrastructureConfigurationRun
    }

    assert_equal expected, Controller::RUN_DATASETS
  end

  def test_valid_dataset_resolution
    Controller::DATASETS.each do |dataset, definition|
      controller = controller_with_params(dataset: dataset)
      controller.send(:configure_dataset)

      assert_equal definition.fetch(:model),
        controller.instance_variable_get(:@model)

      assert_equal dataset,
        controller.instance_variable_get(:@dataset)
    end
  end

  def test_invalid_dataset_resolution
    [
      "User",
      "Kernel",
      "Object",
      "ActiveRecord::Base",
      "../services",
      "unknown",
      "SERVICES",
      "services "
    ].each do |value|
      controller = controller_with_params(dataset: value)

      assert_raises(ActiveRecord::RecordNotFound) do
        controller.send(:configure_dataset)
      end
    end
  end

  def test_invalid_discovery_dataset_resolution
    [
      "User",
      "Kernel",
      "Object",
      "unknown",
      "../services"
    ].each do |value|
      controller = controller_with_params(dataset: value)

      assert_raises(ActiveRecord::RecordNotFound) do
        controller.discovery
      end
    end
  end

  def test_allowlist_immutability
    assert Controller::DATASETS.frozen?
    assert Controller::RUN_DATASETS.frozen?

    Controller::DATASETS.each_value do |definition|
      assert definition.frozen?
    end
  end

  def test_dynamic_reflection_removed
    source = File.read(
      Rails.root.join(
        "app/controllers/enterprise_infrastructure_controller.rb"
      )
    )

    refute_match(
      /\b(?:constantize|safe_constantize|const_get)\b/,
      source
    )
  end

  def test_authorisation_and_sanitisation_preserved
    source = File.read(
      Rails.root.join(
        "app/controllers/enterprise_infrastructure_controller.rb"
      )
    )

    assert_includes source,
      "require_portal_permission(:infrastructure_read)"

    assert_includes source, "sanitize_sql_like"

    assert_includes source,
      "InfrastructureServices::PropertySanitizer.call"
  end
end
