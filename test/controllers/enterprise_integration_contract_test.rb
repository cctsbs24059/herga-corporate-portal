require "test_helper"

class EnterpriseIntegrationContractTest < ActiveSupport::TestCase
  test "integration controller inherits central application policy" do
    assert_equal ApplicationController,
      EnterpriseIntegrationController.superclass
  end

  test "authentication precedes administrator authorisation" do
    callbacks = EnterpriseIntegrationController
      ._process_action_callbacks
      .select { |callback| callback.kind == :before }
      .map(&:filter)

    required = [
      :authenticate_user!,
      :verify_active_directory_access,
      :require_portal_administrator
    ]

    positions = required.map do |name|
      assert_includes callbacks, name
      callbacks.index(name)
    end

    assert_equal positions.sort, positions
  end

  test "integration controller exposes only reporting actions" do
    assert_equal %w[context index],
      EnterpriseIntegrationController.action_methods.to_a.sort
  end

  test "dashboard GET route resolves correctly" do
    route = Rails.application.routes.recognize_path(
      "/enterprise_integration",
      method: :get
    )

    assert_equal "enterprise_integration", route[:controller]
    assert_equal "index", route[:action]
  end

  test "context GET route resolves correctly" do
    route = Rails.application.routes.recognize_path(
      "/enterprise_integration/context",
      method: :get
    )

    assert_equal "enterprise_integration", route[:controller]
    assert_equal "context", route[:action]
  end
end
