require "test_helper"

module EnterpriseIntegration
  class OperationalContextTest < ActiveSupport::TestCase
    test "existing integration associations satisfy contract" do
      assert OperationalContext.verify_contract!
    end

    test "unsupported event types are rejected" do
      assert_raises(ArgumentError) do
        OperationalContext.new.from_event(Object.new)
      end
    end

    test "unsupported configuration item types are rejected" do
      assert_raises(ArgumentError) do
        OperationalContext.new.from_configuration_item(Object.new)
      end
    end

    test "unassociated monitoring event remains unresolved" do
      event = EnterpriseMonitoringEvent.new

      result = OperationalContext.new.from_event(event)

      assert_nil result[:configuration_item]
      assert_nil result[:monitoring_target]
      assert_equal "Unresolved",
                   result[:configuration_item_resolution]
      assert_equal "NotEstablished",
                   result[:event_incident_correlation]
      assert_includes result[:gaps],
                      "Configuration item unavailable"
      assert_includes result[:gaps],
                      "Monitoring target unavailable"
      assert result[:read_only]
    end

    test "unassociated operational event remains unresolved" do
      event = EnterpriseOperationalEvent.new

      result = OperationalContext.new.from_event(event)

      assert_equal "Unresolved",
                   result[:configuration_item_resolution]
      assert_empty result[:related_tickets]
      assert_empty result[:related_changes]
    end

    test "empty population is not reported as full coverage" do
      metric = Coverage.new.send(:metric, 0, 0)

      assert_nil metric[:coverage_percentage]
      assert_equal 0, metric[:unresolved]
    end

    test "coverage distinguishes resolved and unresolved records" do
      metric = Coverage.new.send(:metric, 10, 7)

      assert_equal 10, metric[:total]
      assert_equal 7, metric[:resolved]
      assert_equal 3, metric[:unresolved]
      assert_equal 70.0, metric[:coverage_percentage]
    end

    test "invalid coverage population is rejected" do
      assert_raises(ArgumentError) do
        Coverage.new.send(:metric, 2, 3)
      end
    end

    test "live test database coverage has internally consistent metrics" do
      report = Coverage.call

      assert report[:read_only]

      report.each_value do |value|
        next unless value.is_a?(Hash) && value.key?(:total)

        assert_equal value[:total],
                     value[:resolved] + value[:unresolved]
      end
    end
  end
end
