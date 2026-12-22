require "test_helper"
require "minitest/mock"

module EnterpriseIntegration
  class SourceIdentityTest < ActiveSupport::TestCase
    test "empty source population has no coverage percentage" do
      result = SourceIdentity.new.call(
        CmdbSourceReference.none
      )

      assert_equal 0, result[:total]
      assert_equal 0, result[:resolved]
      assert_nil result[:coverage_percentage]
    end

    test "unapproved source types are never constantized" do
      reference = CmdbSourceReference.new(
        source_system: "Infrastructure",
        source_record_type: "User",
        source_record_id: 1,
        status: "Active"
      )

      result = SourceIdentity.new.assess_batch([ reference ]).first

      assert_equal "UnapprovedSource", result[:resolution]
    end

    test "inactive references are excluded from resolution" do
      reference = CmdbSourceReference.new(
        source_system: "Infrastructure",
        source_record_type: "InfrastructureAsset",
        source_record_id: 1,
        status: "Retired"
      )

      result = SourceIdentity.new.assess_batch([ reference ]).first

      assert_equal "InactiveReference", result[:resolution]
    end

    test "invalid source identifiers are rejected" do
      reference = CmdbSourceReference.new(
        source_system: "Infrastructure",
        source_record_type: "InfrastructureAsset",
        source_record_id: 0,
        status: "Active"
      )

      result = SourceIdentity.new.assess_batch([ reference ]).first

      assert_equal "InvalidIdentifier", result[:resolution]
    end

    test "existing infrastructure source resolves" do
      identifier = 424242

      reference = CmdbSourceReference.new(
        source_system: "Infrastructure",
        source_record_type: "InfrastructureAsset",
        source_record_id: identifier,
        status: "Active"
      )

      relation = Minitest::Mock.new

      relation.expect(
        :pluck,
        [ identifier ],
        [ :id ]
      )

      expected_lookup = lambda do |*arguments|
        assert_equal(
          [ { id: [ identifier ] } ],
          arguments
        )

        relation
      end

      InfrastructureAsset.stub(:where, expected_lookup) do
        result = SourceIdentity.new
          .assess_batch([ reference ])
          .first

        assert_equal "Resolved", result[:resolution]

        assert_equal identifier,
          result[:source_record_id].to_i

        assert_equal "InfrastructureAsset",
          result[:source_record_type]
      end

      assert relation.verify
    end

    test "missing approved source record remains unresolved" do
      identifier = InfrastructureAsset.maximum(:id).to_i + 1

      reference = CmdbSourceReference.new(
        source_system: "Infrastructure",
        source_record_type: "InfrastructureAsset",
        source_record_id: identifier,
        status: "Active"
      )

      result = SourceIdentity.new.assess_batch([ reference ]).first

      assert_equal "MissingRecord", result[:resolution]
    end
  end
end
