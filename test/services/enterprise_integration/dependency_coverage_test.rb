require "test_helper"

class EnterpriseIntegrationDependencyCoverageTest <
  ActiveSupport::TestCase

  test "empty population has no percentage" do
    result =
      EnterpriseIntegration::DependencyCoverage.metric(0, 0)

    assert_nil result[:percentage]
    assert_equal 0, result[:uncovered]
  end

  test "coverage arithmetic is consistent" do
    result =
      EnterpriseIntegration::DependencyCoverage.metric(10, 7)

    assert_equal 70.0, result[:percentage]
    assert_equal 3, result[:uncovered]
  end

  test "invalid coverage is rejected" do
    assert_raises(ArgumentError) do
      EnterpriseIntegration::DependencyCoverage.metric(2, 3)
    end
  end

  test "isolated database coverage reconciles" do
    result = EnterpriseIntegration::DependencyCoverage.call

    assert result[:read_only]

    assert_equal result[:configuration_items],
      result[:connected_configuration_items] +
      result[:disconnected_configuration_items]
  end

  test "service exposure rejects mismatched graph identity" do
    assert_raises(ArgumentError) do
      EnterpriseIntegration::ServiceExposure.call(
        root_id: 1,
        graph: { root_configuration_item_id: 2 }
      )
    end
  end
end
