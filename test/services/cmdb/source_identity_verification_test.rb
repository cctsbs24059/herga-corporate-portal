require "minitest/autorun"
require "active_support"
require "active_support/core_ext/object/blank"

require_relative "../../../app/services/cmdb/source_identity_verification"

class SourceIdentityVerificationTest < Minitest::Test
  Item = Struct.new(:id, :canonical_key)

  Reference = Struct.new(
    :id,
    :cmdb_configuration_item_id,
    :source_system,
    :source_record_type,
    :source_record_id,
    :status,
    :external_identifier,
    :approved,
    :record,
    keyword_init: true
  ) do
    def approved_source?
      approved
    end

    def source_record
      record
    end
  end

  Source = Struct.new(:status, :retired_at)
  Identity = Struct.new(:canonical_key, :external_identifier)

  def setup
    @item = Item.new(100, "resource:1")

    @source = Source.new("Active", nil)

    @identity = Identity.new("resource:1", "external-1")

    @reference = Reference.new(
      id: 1,
      cmdb_configuration_item_id: 100,
      source_system: "EnterpriseConfiguration",
      source_record_type: "InfrastructureConfigurationResource",
      source_record_id: 1,
      status: "Active",
      external_identifier: "external-1",
      approved: true,
      record: @source
    )

    resolver = Object.new
    identity = @identity

    resolver.define_singleton_method(:call) do |_source|
      identity
    end

    @verifier = Cmdb::SourceIdentityVerification.new(
      identity_resolver: resolver
    )
  end

  def verify
    @verifier.call(
      configuration_item: @item,
      reference: @reference
    )
  end

  def test_valid_source
    result = verify

    assert result[:source_identity_verified]
    assert result[:source_record_resolved]
    assert result[:canonical_identity_verified]
    assert result[:external_identity_verified]
    refute result[:technical_lifecycle_verified]
    refute result[:automatic_activation_authorised]
  end

  def test_unsupported_source
    @reference.approved = false
    assert_equal "UnsupportedSourceType", verify[:classification]
  end

  def test_missing_source
    @reference.record = nil
    assert_equal "SourceRecordMissing", verify[:classification]
  end

  def test_reference_ownership
    @reference.cmdb_configuration_item_id = 200
    assert_equal "ReferenceOwnershipMismatch", verify[:classification]
  end

  def test_inactive_reference
    @reference.status = "Missing"
    assert_equal "InactiveSourceReference", verify[:classification]
  end

  def test_retired_source
    @source.retired_at = Time.now
    assert_equal "SourceRecordRetired", verify[:classification]
  end

  def test_inactive_source
    @source.status = "Inactive"
    assert_equal "SourceRecordInactive", verify[:classification]
  end

  def test_canonical_mismatch
    @identity.canonical_key = "resource:2"
    assert_equal "CanonicalIdentityMismatch", verify[:classification]
  end

  def test_canonical_identity_unavailable
    @identity.canonical_key = nil
    assert_equal "CanonicalIdentityUnavailable", verify[:classification]
  end

  def test_external_mismatch
    @identity.external_identifier = "external-2"
    assert_equal "ExternalIdentifierMismatch", verify[:classification]
  end

  def test_external_identity_unavailable
    @reference.external_identifier = nil
    assert_equal "ExternalIdentityUnavailable", verify[:classification]
  end
end
