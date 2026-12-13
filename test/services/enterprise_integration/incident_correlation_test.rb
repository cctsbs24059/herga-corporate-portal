require "test_helper"

module EnterpriseIntegration
  class IncidentCorrelationTest < ActiveSupport::TestCase
    test "governance event population reconciles" do
      result = IncidentCorrelation.call

      assert_equal EnterpriseMonitoringEvent.count,
        result[:governance_events_excluded]

      assert_equal result[:governance_event_count],
        result[:governance_actions].values.sum
    end

    test "decision distribution reconciles" do
      result = IncidentCorrelation.call

      assert_equal result[:assessed_records],
        result[:decision_distribution].values.sum

      assert_equal result[:assessed_records],
        result[:decisions].length
    end

    test "preview exposes no automatic activation authority" do
      result = IncidentCorrelation.call

      assert_equal false, result[:automatic_incident_creation]
      assert_equal false, result[:automatic_incident_correlation]
      assert_equal true, result[:read_only]
    end

    test "unsupported operational evidence is rejected" do
      assert_raises(ArgumentError) do
        IncidentCorrelation.new.assess_operational_event(
          EnterpriseMonitoringEvent.new
        )
      end
    end

    test "unsupported alert evidence is rejected" do
      assert_raises(ArgumentError) do
        IncidentCorrelation.new.assess_alert(
          EnterpriseMonitoringEvent.new
        )
      end
    end

    test "unassigned operational event cannot propose incident" do
      event = EnterpriseOperationalEvent.new

      result = IncidentCorrelation.new
        .assess_operational_event(event)

      assert_equal "IdentityReview", result[:decision]
      assert_nil result[:configuration_item_id]
    end
  end
end
