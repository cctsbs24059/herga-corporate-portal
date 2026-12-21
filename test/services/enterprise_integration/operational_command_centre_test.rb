require "test_helper"

module EnterpriseIntegration
  class OperationalCommandCentreTest < ActiveSupport::TestCase
    test "dashboard exposes command centre intelligence" do
      result = Dashboard.call.fetch(:operational_command_centre)

      assert result[:read_only]
      assert_equal AttentionPolicy::VERSION, result[:policy_version]
    end

    test "estate populations reconcile with registered models" do
      result = Dashboard.call.fetch(:operational_command_centre)

      OperationalCommandCentre::ESTATE_MODELS.each do |key, name|
        assert_equal name.constantize.count, result[:estate].fetch(key)
      end
    end

    test "coverage indicators reconcile arithmetically" do
      result = Dashboard.call.fetch(:operational_command_centre)

      assert_operator result[:coverage].size, :>=, 8

      result[:coverage].each do |metric|
        assert_equal metric[:total],
                     metric[:covered] + metric[:uncovered]
      end
    end

    test "management attention entries require positive populations" do
      result = Dashboard.call.fetch(:operational_command_centre)

      assert_equal result[:management_attention].size,
                   result[:management_attention_categories]

      result[:management_attention].each do |item|
        assert_operator item[:count], :>, 0
        assert_equal "NotAssigned", item[:operational_severity]
        refute item[:automatic_remediation]
      end
    end

    test "command centre does not infer enterprise availability" do
      result = Dashboard.call.fetch(:operational_command_centre)

      assert_equal "NotEstablished", result[:enterprise_availability]
      assert_equal "NotEstablished", result[:actual_business_disruption]
    end

    test "operational automation remains disabled" do
      result = Dashboard.call.fetch(:operational_command_centre)

      refute result[:automatic_remediation]
      refute result[:automatic_priority_assignment]
      refute result[:operational_mutation_authorised]
    end

    test "navigation exposes only local application paths" do
      result = Dashboard.call.fetch(:operational_command_centre)

      assert result[:navigation].any?

      result[:navigation].each do |item|
        assert item[:path].start_with?("/")
        refute item[:path].start_with?("//")
      end
    end

    test "command centre preserves registered estate populations" do
      before = OperationalCommandCentre::ESTATE_MODELS.to_h do |key, name|
        [ key, name.constantize.count ]
      end

      Dashboard.call

      after = OperationalCommandCentre::ESTATE_MODELS.to_h do |key, name|
        [ key, name.constantize.count ]
      end

      assert_equal before, after
    end
  end
end
