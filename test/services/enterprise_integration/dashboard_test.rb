require "test_helper"

module EnterpriseIntegration
  class DashboardTest < ActiveSupport::TestCase
    test "dashboard exposes all six integration metrics" do
      result = Dashboard.call

      assert_equal 6, result[:metrics].length
      assert_equal true, result[:read_only]

      result[:metrics].each do |metric|
        assert_equal metric[:total],
          metric[:resolved] + metric[:unresolved]
      end
    end

    test "source identity population reconciles" do
      identity = Dashboard.call.fetch(:source_identity)

      assert_equal identity[:total],
        identity[:resolved] +
        identity[:unresolved] +
        identity[:inactive]
    end

    test "unsupported explorer record type is rejected" do
      assert_raises(ArgumentError) do
        Dashboard.context("User", "1")
      end
    end

    test "invalid explorer identifiers are rejected" do
      [ "0", "-1", "abc", "1 OR 1=1", "9223372036854775808" ].each do |id|
        assert_raises(ArgumentError) do
          Dashboard.context("configuration_item", id)
        end
      end
    end

    test "missing configuration item raises record not found" do
      id = CmdbConfigurationItem.maximum(:id).to_i + 1

      assert_raises(ActiveRecord::RecordNotFound) do
        Dashboard.context("configuration_item", id.to_s)
      end
    end
  end
end
