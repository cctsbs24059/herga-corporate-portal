require "test_helper"

class EnterpriseIntegrationExecutiveIntelligenceTest < ActiveSupport::TestCase
  Service = EnterpriseIntegration::ExecutiveIntelligence

  def dashboard
    EnterpriseIntegration::Dashboard.call.merge(
      impact_readiness: EnterpriseIntegration::ImpactReadiness.call
    )
  end

  test "executive reporting preserves source estate populations" do
    source = dashboard
    result = Service.call(dashboard: source)

    assert_equal source[:operational_command_centre][:estate],
                 result[:estate]

    assert_equal CmdbConfigurationItem.count,
                 result[:estate][:configuration_items]

    assert_equal GrcRisk.count,
                 result[:governance_populations]["GrcRisk"][:count]

    assert_equal CyberIncident.count,
                 result[:governance_populations]["CyberIncident"][:count]
  end

  test "strategic indicators reconcile their populations" do
    result = Service.call(dashboard: dashboard)

    assert_equal 32, result[:strategic_indicator_count]

    result[:strategic_indicators].each do |indicator|
      assert_equal indicator[:total],
                   indicator[:covered] + indicator[:uncovered]

      assert_equal true, indicator[:read_only]

      if indicator[:total].zero?
        assert_nil indicator[:percentage]
        assert_equal "NotAssessed", indicator[:state]
      else
        assert_equal(
          (indicator[:covered].to_f * 100 /
            indicator[:total]).round(2),
          indicator[:percentage]
        )
      end
    end
  end

  test "assurance states are not promoted to certification" do
    result = Service.call(dashboard: dashboard)

    assert_equal "NotEstablished",
                 result[:assurance][:enterprise_availability]

    assert_equal "NotDetermined",
                 result[:assurance][:risk_appetite_compliance]

    assert_equal "NotEstablished",
                 result[:assurance][:control_effectiveness]

    assert_equal "NotCertified",
                 result[:assurance][:cybersecurity_compliance]

    assert_nil result[:enterprise_health_score]
  end

  test "management attention is preserved without duplication" do
    source = dashboard
    result = Service.call(dashboard: source)

    assert_equal source[:operational_command_centre][:management_attention],
                 result[:management_attention]

    assert_equal result[:management_attention].size,
                 result[:management_attention_categories]
  end

  test "executive navigation is deduplicated" do
    result = Service.call(dashboard: dashboard)

    paths = result[:navigation].map { |item| item.fetch(:path) }

    assert_equal paths.uniq, paths

    assert_includes paths, "/enterprise_integration"

    assert paths.all? { |path|
      path.start_with?("/") && !path.start_with?("//")
    }
  end

  test "operational automation is not authorised" do
    result = Service.call(dashboard: dashboard)

    %i[
      automatic_priority_assignment
      automatic_remediation
      automatic_risk_acceptance
      automatic_control_certification
      automatic_compliance_certification
      operational_mutation_authorised
    ].each do |key|
      assert_equal false, result.fetch(key)
    end

    assert_equal true, result[:read_only]
  end

  test "unapproved reporting sources are rejected" do
    source = dashboard.merge(read_only: false)

    assert_raises(ArgumentError) do
      Service.call(dashboard: source)
    end
  end

  test "missing impact readiness is rejected" do
    source = dashboard.except(:impact_readiness)

    assert_raises(KeyError) do
      Service.call(dashboard: source)
    end
  end
end
