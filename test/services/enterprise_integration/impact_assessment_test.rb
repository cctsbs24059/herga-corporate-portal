require "test_helper"

class EnterpriseIntegrationImpactAssessmentTest <
  ActiveSupport::TestCase

  def qualified(**overrides)
    EnterpriseIntegration::ImpactAssessment.operational_dependency?(
      **{
        dependency_status: "Active",
        service_status: "Active",
        ci_status: "Active"
      }.merge(overrides)
    )
  end

  def advice(**overrides)
    EnterpriseIntegration::ImpactAssessment.priority_advice(
      **{
        root_status: "Active",
        root_criticality: "High",
        services: [
          {
            operational_dependencies: 1,
            criticality: "High"
          }
        ],
        complete: true
      }.merge(overrides)
    )
  end

  test "fully active dependency is operationally qualified" do
    assert qualified
  end

  test "inactive dependency is not operationally qualified" do
    refute qualified(dependency_status: "Inactive")
  end

  test "planned service is not operationally qualified" do
    refute qualified(service_status: "Planned")
  end

  test "unknown CI lifecycle is not operationally qualified" do
    refute qualified(ci_status: "Unknown")
  end

  test "retired CI is not operationally qualified" do
    refute qualified(ci_status: "Retired")
  end

  test "unknown root criticality blocks priority readiness" do
    result = advice(root_criticality: "Unknown")

    assert_equal "InsufficientGovernedEvidence",
      result[:assessment]

    assert_nil result[:assigned_priority]
  end

  test "unknown service criticality blocks priority readiness" do
    result = advice(
      services: [
        {
          operational_dependencies: 1,
          criticality: "Unknown"
        }
      ]
    )

    assert_equal "InsufficientGovernedEvidence",
      result[:assessment]
  end

  test "incomplete graph blocks priority readiness" do
    result = advice(complete: false)

    assert_equal "InsufficientGovernedEvidence",
      result[:assessment]
  end

  test "absence of operational services blocks priority readiness" do
    result = advice(services: [])

    assert_equal "InsufficientGovernedEvidence",
      result[:assessment]
  end

  test "qualified evidence permits manual review only" do
    result = advice

    assert_equal "EligibleForManualPriorityReview",
      result[:assessment]

    assert_nil result[:assigned_priority]
    refute result[:actual_outage_verified]
  end

  test "readiness populations reconcile" do
    result = EnterpriseIntegration::ImpactReadiness.call

    assert result[:read_only]

    assert_operator(
      result[:configuration_items][:active],
      :<=,
      result[:configuration_items][:total]
    )

    assert_operator(
      result[:service_dependencies][:qualified_operational],
      :<=,
      result[:service_dependencies][:active]
    )

    refute result[:operational_priority_automation]
  end
end
