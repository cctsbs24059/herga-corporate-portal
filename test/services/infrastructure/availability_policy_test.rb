# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "securerandom"

module Infrastructure
  class AvailabilityPolicyTest < ActiveSupport::TestCase
    def asset(type, override: "Inherit", status: "Active")
      InfrastructureAsset.create!(
        hostname: "WP1B2-#{SecureRandom.hex(6)}", asset_type: type,
        environment: "Test", status: status, source: "Manual",
        availability_monitoring_override: override
      )
    end

    def result(asset, icmp: "Unreachable", eligible: true, checked_at: Time.current)
      InfrastructureConnectivityResult.create!(
        infrastructure_asset: asset, dns_status: "Resolved", icmp_status: icmp,
        availability_eligible: eligible, checked_at: checked_at
      )
    end

    def incident(asset)
      InfrastructureIncident.create!(
        infrastructure_asset: asset, incident_type: InfrastructureIncident::TYPE_ICMP,
        status: "Open", severity: "Critical", consecutive_failures: 3,
        first_detected_at: 20.minutes.ago, last_observed_at: 10.minutes.ago
      )
    end

    test "SQL and predicate agree for every classification, lifecycle and override" do
      assets = InfrastructureAsset::ASSET_TYPES.product(
        AvailabilityPolicy::OVERRIDES, InfrastructureAsset::STATUSES
      ).map { |type, override, status| asset(type, override: override, status: status) }
      ids = assets.map(&:id)
      expected = assets.select(&:availability_monitoring_eligible?).map(&:id).sort
      assert_equal expected, InfrastructureAsset.availability_eligible.where(id: ids).pluck(:id).sort
      assert assets.find { |a| a.asset_type == "Unclassified Computer" && a.status == "Active" && a.availability_monitoring_override == "Inherit" }.availability_monitoring_eligible?
      assert assets.none? { |a| a.status == "Retired" && a.availability_monitoring_eligible? }
    end

    test "queued excluded asset is skipped without network probe or invented outcome" do
      workstation = asset("Windows Workstation")
      run = InfrastructureMonitoringRun.create!(status: "Queued", total_assets: 1)
      Resolv.stub(:getaddresses, ->(*) { flunk "Excluded asset probed" }) do
        assert_no_difference "InfrastructureConnectivityResult.count" do
          ConnectivityBatchJob.new.perform(run.id, [ workstation.id ])
        end
      end
      run.reload
      assert_equal "Completed", run.status
      assert_equal 1, run.processed_assets
      assert_equal 1, run.skipped_assets
      assert_equal [ 0, 0, 0, 0 ], [ run.reachable_assets, run.unreachable_assets, run.unknown_assets, run.failed_checks ]
    end

    test "manual diagnostic for excluded client is retained but cannot create or clear incident" do
      workstation = asset("Windows Workstation")
      existing = incident(workstation)
      Resolv.stub(:getaddresses, [ "192.0.2.1" ]) do
        status = Object.new
        status.define_singleton_method(:success?) { true }
        Open3.stub(:capture3, [ "time=1.0 ms", "", status ]) do
          assert_difference "InfrastructureConnectivityResult.count", 1 do
            ConnectivityCheck.new(workstation).call
          end
        end
      end
      check = InfrastructureConnectivityResult.where(infrastructure_asset: workstation).last
      assert_equal "Reachable", check.icmp_status
      assert_not check.availability_eligible?
      assert_equal "Open", existing.reload.status
      assert_equal "Not Monitored", HealthEvaluator.new(workstation).call.status
    end

    test "availability assessment omits excluded assets and excluded diagnostic evidence" do
      workstation = asset("Windows Workstation")
      server = asset("Windows Server")
      as_of = Time.current.change(min: 0, sec: 0, usec: 0)
      result(workstation, checked_at: as_of - 5.minutes)
      result(server, checked_at: as_of - 5.minutes, eligible: false)
      result(server, checked_at: as_of - 4.minutes, icmp: "Reachable")
      AvailabilityAssessor.new(as_of: as_of).call
      assert_not InfrastructureAvailabilityAssessment.exists?(infrastructure_asset: workstation, period_end: as_of)
      assessment = InfrastructureAvailabilityAssessment.find_by!(infrastructure_asset: server, period_end: as_of)
      assert_equal 1, assessment.total_checks
      assert_equal "MeetsThreshold", assessment.assessment_status
    end

    test "excluded pending notification is permanently suppressed without a delivery attempt" do
      workstation = asset("Windows Workstation")
      source = incident(workstation)
      notification = InfrastructureNotification.create!(
        event_key: "WP1B2-#{SecureRandom.hex(8)}", event_type: "IncidentOpened",
        source_type: "InfrastructureIncident", source_id: source.id,
        occurred_at: source.first_detected_at, recipient: NotificationSettings::RECIPIENT,
        status: "Pending"
      )
      NotificationSettings.stub(:enabled?, true) do
        NotificationSettings.stub(:activation_time, 1.hour.ago) do
          MicrosoftGraphMailSender.stub(:new, ->(*) { flunk "Suppressed notification submitted" }) do
            assert_no_difference "InfrastructureNotificationAttempt.count" do
              NotificationDeliveryJob.new.perform(notification.id)
            end
          end
        end
      end
      assert_equal "Suppressed", notification.reload.status
      assert_not_nil notification.policy_suppressed_at
      assert_equal "Open", source.reload.status
      workstation.update!(availability_monitoring_override: "Enabled")
      AvailabilityNotificationPolicy.sweep_pending!
      assert_equal "Suppressed", notification.reload.status
    end

    test "re-enabling monitoring does not count diagnostics taken before eligibility changed" do
      workstation = asset("Windows Workstation")
      result(workstation, eligible: false, checked_at: 1.minute.ago)
      workstation.update!(availability_monitoring_override: "Enabled")
      assert_not_nil workstation.availability_policy_changed_at
      assert_empty AvailabilityPolicy.current_results(workstation)
      assert workstation.availability_monitoring_eligible?
    end
  end
end
