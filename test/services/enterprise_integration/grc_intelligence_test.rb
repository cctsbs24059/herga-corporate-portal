require "test_helper"

module EnterpriseIntegration
  class GrcIntelligenceTest < ActiveSupport::TestCase
    test "registered model relationships satisfy integration contract" do
      assert GrcIntelligence.verify_contract!
    end

    test "dashboard exposes integrated governance intelligence" do
      dashboard = Dashboard.call

      assert dashboard[:grc_intelligence][:read_only]
      assert dashboard[:operational_command_centre][:read_only]
    end

    test "governance populations reconcile with registered models" do
      result = GrcIntelligence.call

      GrcIntelligence::MODELS.each do |name|
        assert_equal name.constantize.count,
          result[:populations].fetch(name)
      end
    end

    test "all evidence coverage populations reconcile" do
      result = GrcIntelligence.call

      metrics = result[:risk_coverage] +
        result[:control_coverage] +
        result[:cybersecurity_coverage]

      assert_equal 17, metrics.size

      metrics.each do |metric|
        assert_equal metric[:total],
          metric[:covered] + metric[:uncovered]

        refute metric[:effectiveness_established]
        refute metric[:compliance_certified]
      end
    end

    test "governance intelligence cannot certify enterprise compliance" do
      result = GrcIntelligence.call

      assert_equal "NotDetermined",
        result[:enterprise_risk_appetite_compliance]

      assert_equal "NotEstablished",
        result[:enterprise_control_effectiveness]

      assert_equal "NotCertified",
        result[:enterprise_cyber_compliance]
    end

    test "all automatic governance decisions remain disabled" do
      result = GrcIntelligence.call

      refute result[:automatic_risk_acceptance]
      refute result[:automatic_control_certification]
      refute result[:automatic_finding_closure]
      refute result[:automatic_remediation]
      refute result[:operational_mutation_authorised]
    end

    test "risk sample population is bounded" do
      result = GrcIntelligence.call

      assert_operator result[:risk_samples].size,
        :<=, GrcIntelligence::SAMPLE_LIMIT
    end

    test "governance review entries require positive populations" do
      result = GrcIntelligence.call

      assert_equal result[:management_attention].size,
        result[:management_attention_categories]

      result[:management_attention].each do |item|
        assert_operator item[:count], :>, 0
        refute item[:automatic_risk_acceptance]
      end
    end

    test "optional risk acceptance links do not generate mandatory reviews" do
      result = GrcIntelligence.call

      titles = result[:management_attention].map do |item|
        item[:title]
      end

      refute_includes titles, "Risks with registered acceptances"
      refute_includes titles, "Risks with registered tickets"
      refute_includes titles, "Risks with registered changes"
    end

    test "reporting preserves registered governance populations" do
      before = GrcIntelligence::MODELS.to_h do |name|
        [ name, name.constantize.count ]
      end

      GrcIntelligence.call

      after = GrcIntelligence::MODELS.to_h do |name|
        [ name, name.constantize.count ]
      end

      assert_equal before, after
    end

    test "navigation exposes local paths only" do
      result = GrcIntelligence.call

      result[:navigation].each do |item|
        assert item[:path].start_with?("/")
        refute item[:path].start_with?("//")
      end
    end

    test "command centre incorporates governance review categories" do
      dashboard = Dashboard.call

      grc = dashboard.fetch(:grc_intelligence)
      command = dashboard.fetch(:operational_command_centre)

      grc[:management_attention].each do |item|
        assert_includes command[:management_attention], item
      end

      assert_equal command[:management_attention].size,
        command[:management_attention_categories]
    end
  end
end
