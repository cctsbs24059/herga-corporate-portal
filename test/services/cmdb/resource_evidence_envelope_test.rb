require "minitest/autorun"
require "securerandom"

require_relative "../../../app/services/cmdb/resource_evidence_envelope"

class ResourceEvidenceEnvelopeTest < Minitest::Test
  Envelope = Cmdb::ResourceEvidenceEnvelope

  def setup
    @secret = SecureRandom.hex(48)
    @now = Time.now.utc

    @payload = {
      "schema_version" => 1,
      "purpose" => Envelope::PURPOSE,
      "collector_code" => "TEST-COLLECTOR",
      "target_id" => 27,
      "platform" => "Windows",
      "configuration_item_id" => 2041,
      "execution_id" => SecureRandom.uuid,
      "observed_at" => (@now - 10).iso8601,
      "observations" => [
        {
          "resource_type" => "DNSZone",
          "name" => "example.test"
        }
      ]
    }
  end

  def verify(
    content: JSON.generate(@payload),
    signature: nil,
    secret: @secret,
    collector_code: "TEST-COLLECTOR",
    target_id: 27,
    platform: "Windows",
    configuration_item_id: 2041
  )
    signature ||= Envelope.signature(
      secret: secret,
      content: content
    )

    Envelope.verify!(
      content: content,
      signature: signature,
      secret: secret,
      collector_code: collector_code,
      target_id: target_id,
      platform: platform,
      configuration_item_id: configuration_item_id,
      now: @now
    )
  end

  def assert_rejected(reason, **options)
    error = assert_raises(
      Envelope::VerificationError
    ) do
      verify(**options)
    end

    assert_equal reason, error.message
  end

  def test_valid_signature
    result = verify

    assert result[:signature_verified]
    assert_equal @payload["execution_id"], result[:execution_id]
    assert_equal 64, result[:source_sha256].size
  end

  def test_signature_does_not_establish_resource_state
    result = verify

    refute result[:collector_scope_verified]
    refute result[:provenance_verified]
    refute result[:resource_identity_verified]
    refute result[:resource_state_verified]
    refute result[:technical_lifecycle_verified]
    refute result[:automatic_activation_authorised]
  end

  def test_tampered_content
    original = JSON.generate(@payload)

    signature = Envelope.signature(
      secret: @secret,
      content: original
    )

    @payload["observations"][0]["name"] = "modified.test"

    assert_rejected(
      "SignatureVerificationFailed",
      signature: signature
    )
  end

  def test_invalid_signature
    assert_rejected(
      "SignatureVerificationFailed",
      signature: "0" * 64
    )
  end

  def test_invalid_signature_format
    assert_rejected(
      "InvalidSignatureFormat",
      signature: "invalid"
    )
  end

  def test_short_secret
    assert_rejected(
      "InvalidCollectorCredential",
      secret: "short"
    )
  end

  def test_collector_scope
    assert_rejected(
      "CollectorScopeMismatch",
      collector_code: "OTHER"
    )
  end

  def test_target_scope
    assert_rejected(
      "CollectorScopeMismatch",
      target_id: 999
    )
  end

  def test_platform_scope
    assert_rejected(
      "CollectorScopeMismatch",
      platform: "HyperV"
    )
  end

  def test_configuration_item_scope
    assert_rejected(
      "CollectorScopeMismatch",
      configuration_item_id: 999
    )
  end

  def test_stale_evidence
    @payload["observed_at"] = (@now - 600).iso8601

    assert_rejected("EvidenceStale")
  end

  def test_future_evidence
    @payload["observed_at"] = (@now + 600).iso8601

    assert_rejected("FutureDatedEvidence")
  end

  def test_invalid_execution_identity
    @payload["execution_id"] = "invalid"

    assert_rejected("InvalidExecutionIdentity")
  end

  def test_invalid_schema
    @payload["schema_version"] = 99

    assert_rejected("UnsupportedEvidenceSchema")
  end

  def test_invalid_purpose
    @payload["purpose"] = "OTHER"

    assert_rejected("UnsupportedEvidenceSchema")
  end

  def test_empty_observations
    @payload["observations"] = []

    assert_rejected("InvalidObservations")
  end

  def test_invalid_observation_type
    @payload["observations"] = [ "invalid" ]

    assert_rejected("InvalidObservations")
  end

  def test_malformed_json
    assert_rejected(
      "MalformedEvidenceEnvelope",
      content: "{invalid"
    )
  end

  def test_invalid_timestamp
    @payload["observed_at"] = "invalid"

    assert_rejected("MalformedEvidenceEnvelope")
  end

  def test_oversized_content
    assert_rejected(
      "InvalidEvidenceSize",
      content: "x" * (Envelope::MAXIMUM_BYTES + 1)
    )
  end
end
