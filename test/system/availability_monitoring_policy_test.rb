# frozen_string_literal: true

require "test_helper"
require "action_dispatch/system_test_case"
require "warden/test/helpers"
require "minitest/mock"
require "securerandom"

# The real controller, routes, permission matrix, templates, form and persistence
# are exercised in a browser. Only external AD role lookup is replaced with
# test identities; Warden's test helper establishes the authenticated session.
class AvailabilityMonitoringPolicyTest < ActionDispatch::SystemTestCase
  include Warden::Test::Helpers

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    Warden.test_mode!
    token = SecureRandom.hex(6)
    @actor = User.create!(username: "wp1h3b-#{token}", admin: false)
    @workstation = create_asset("Windows Workstation", "WP1H3B-W-#{token}")
    @server = create_asset("Windows Server", "WP1H3B-S-#{token}")
  end

  teardown do
    Warden.test_reset!
  end

  test "inherited workstation exclusion and server inclusion are visible to an administrator" do
    as_role(:infrastructure_admin) do
      visit infrastructure_asset_path(@workstation)
      assert_current_path infrastructure_asset_path(@workstation)

      within(policy_panel) do
        assert_selector "strong", exact_text: "Excluded"
        assert_text "Workstation excluded by default"
        assert_text "Override: Inherit"
        assert_text "Manual diagnostics remain available"
        assert_policy_controls
      end

      visit infrastructure_asset_path(@server)
      assert_current_path infrastructure_asset_path(@server)

      within(policy_panel) do
        assert_selector "strong", exact_text: "Included"
        assert_text "Included by asset classification"
        assert_text "Override: Inherit"
        assert_policy_controls
      end
    end
  end

  test "read-only auditor sees policy but cannot see management controls" do
    as_role(:auditor) do
      visit infrastructure_asset_path(@workstation)
      assert_current_path infrastructure_asset_path(@workstation)

      within(policy_panel) do
        assert_selector "strong", exact_text: "Excluded"
        assert_text "Workstation excluded by default"
        assert_no_selector "select[name='availability_monitoring_override']"
        assert_no_field "policy_reason"
        assert_no_button "Save monitoring policy"
      end
    end

    assert_equal "Inherit", @workstation.reload.availability_monitoring_override
    assert_not InfrastructureAvailabilityPolicyChange.exists?(infrastructure_asset_id: @workstation.id)
  end

  test "administrator enables a workstation through the real form with an audit reason" do
    reason = "Isolated system test: always-on workstation"

    as_role(:infrastructure_admin) do
      visit infrastructure_asset_path(@workstation)

      within(policy_panel) do
        assert_selector "strong", exact_text: "Excluded"
        select "Enabled", from: "availability_monitoring_override"
        fill_in "policy_reason", with: reason
        click_button "Save monitoring policy"
      end

      assert_current_path infrastructure_asset_path(@workstation)
      within(policy_panel) do
        assert_selector "strong", exact_text: "Included"
        assert_text "Explicitly enabled"
        assert_text "Override: Enabled"
      end
    end

    assert_equal "Enabled", @workstation.reload.availability_monitoring_override
    assert @workstation.availability_monitoring_eligible?
    changes = InfrastructureAvailabilityPolicyChange.where(infrastructure_asset_id: @workstation.id)
    assert_equal 1, changes.count
    event = changes.first
    assert_equal @actor.id, event.user_id
    assert_equal "Inherit", event.previous_override
    assert_equal "Enabled", event.new_override
    assert_equal reason, event.reason
    assert_equal "Inherit", @server.reload.availability_monitoring_override
  end

  private

  def create_asset(type, hostname)
    InfrastructureAsset.create!(
      hostname: hostname,
      asset_type: type,
      status: "Active",
      environment: "Test",
      source: "Manual",
      availability_monitoring_override: "Inherit"
    )
  end

  def as_role(role)
    resolver = ->(username) { username == @actor.username ? [ role ] : nil }
    ActiveDirectoryAuthenticator.stub(:current_roles, resolver) do
      login_as @actor, scope: :user
      yield
    end
  end

  def policy_panel
    find("h2", exact_text: "Availability monitoring").ancestor(".card-body")
  end

  def assert_policy_controls
    assert_selector "select[name='availability_monitoring_override'] option", count: 3
    %w[Inherit Enabled Excluded].each do |choice|
      assert_selector "select[name='availability_monitoring_override'] option", exact_text: choice
    end
    assert_field "policy_reason"
    assert_button "Save monitoring policy"
  end
end
