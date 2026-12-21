require "test_helper"

class EnterpriseIntegrationExecutiveIndicatorPolicyTest < ActiveSupport::TestCase
  Policy = EnterpriseIntegration::ExecutiveIndicatorPolicy

  def coverage(total, covered)
    Policy.coverage(
      domain: "Test",
      label: "Evidence",
      total: total,
      covered: covered
    )
  end

  test "empty population is not assessed" do
    result = coverage(0, 0)

    assert_nil result[:percentage]
    assert_equal "NotAssessed", result[:state]
    assert_equal 0, result[:uncovered]
  end

  test "complete coverage is not operational certification" do
    result = coverage(10, 10)

    assert_equal 100.0, result[:percentage]
    assert_equal "CoverageComplete", result[:state]
    assert_equal false, result[:operational_health_established]
    assert_equal false, result[:compliance_certified]
  end

  test "partial coverage is calculated correctly" do
    result = coverage(3, 2)

    assert_equal 66.67, result[:percentage]
    assert_equal 1, result[:uncovered]
    assert_equal "EvidenceGap", result[:state]
  end

  test "zero coverage with positive population is an evidence gap" do
    result = coverage(10, 0)

    assert_equal 0.0, result[:percentage]
    assert_equal "EvidenceGap", result[:state]
  end

  test "invalid populations are rejected" do
    [ [ -1, 0 ], [ 1, -1 ], [ 1, 2 ], [ 1.5, 1 ], [ "1", 1 ] ].each do |total, covered|
      assert_raises(ArgumentError) do
        coverage(total, covered)
      end
    end
  end

  test "empty records do not imply healthy operations" do
    result = Policy.population(0)

    assert_equal "NoRegisteredRecords", result[:state]
    assert_equal false, result[:operational_health_established]
  end

  test "positive population is reported without certification" do
    result = Policy.population(7)

    assert_equal 7, result[:count]
    assert_equal "RecordsAvailable", result[:state]
    assert_equal true, result[:read_only]
  end

  test "invalid record counts are rejected" do
    assert_raises(ArgumentError) { Policy.population(-1) }
    assert_raises(ArgumentError) { Policy.population(nil) }
  end
end
