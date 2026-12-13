require "test_helper"

class EnterpriseIntegrationRelationshipPolicyTest <
  ActiveSupport::TestCase

  def assess(**overrides)
    EnterpriseIntegration::RelationshipPolicy.call(
      **{
        code: "hosted_on",
        source_id: 10,
        target_id: 20,
        status: "Active",
        active: true,
        directional: true,
        name: "Hosted on",
        inverse_name: "Hosts"
      }.merge(overrides)
    )
  end

  test "hosted resource depends on host" do
    assert_equal(
      { provider_id: 20, dependent_id: 10 },
      assess
    )
  end

  test "runtime component depends on platform" do
    assert_equal(
      { provider_id: 20, dependent_id: 10 },
      assess(code: "runs_on", name: "Runs on")
    )
  end

  test "membership is not an operational failure path" do
    assert_nil assess(code: "member_of")
  end

  test "connectivity is excluded" do
    assert_nil assess(code: "connected_to")
  end

  test "containment is excluded" do
    assert_nil assess(code: "contains")
  end

  test "unknown relationship types are excluded" do
    assert_nil assess(code: "unregistered_type")
  end

  test "inactive relationships are excluded" do
    assert_nil assess(status: "Inactive")
  end

  test "retired relationships are excluded" do
    assert_nil assess(status: "Retired")
  end

  test "inactive relationship types are excluded" do
    assert_nil assess(active: false)
  end

  test "non directional types are excluded" do
    assert_nil assess(directional: false)
  end

  test "changed semantics are excluded" do
    assert_nil assess(inverse_name: "Unexpected")
  end

  test "invalid endpoints are excluded" do
    assert_nil assess(source_id: 0)
    assert_nil assess(target_id: nil)
  end

  test "self references are excluded" do
    assert_nil assess(source_id: 20)
  end
end
