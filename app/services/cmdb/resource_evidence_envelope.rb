require "json"
require "digest"
require "openssl"
require "time"
require "active_support/security_utils"

module Cmdb
  class ResourceEvidenceEnvelope
    VERSION = 1
    PURPOSE = "HERGA-CMDB-RESOURCE-EVIDENCE-V1".freeze
    MAXIMUM_BYTES = 2 * 1024 * 1024
    MAXIMUM_AGE_SECONDS = 300

    UUID_PATTERN =
      /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    DIGEST_PATTERN = /\A[0-9a-f]{64}\z/

    class VerificationError < StandardError; end

    def self.signature(secret:, content:)
      OpenSSL::HMAC.hexdigest(
        "SHA256",
        secret,
        "#{PURPOSE}\n#{Digest::SHA256.hexdigest(content)}"
      )
    end

    def self.verify_stored_signature!(content:, signature:, secret:)
      unless content.is_a?(String) &&
             content.bytesize.between?(1, MAXIMUM_BYTES)
        raise VerificationError, "InvalidEvidenceSize"
      end

      unless secret.is_a?(String) && secret.bytesize >= 32
        raise VerificationError, "InvalidCollectorCredential"
      end

      unless signature.is_a?(String) &&
             DIGEST_PATTERN.match?(signature)
        raise VerificationError, "InvalidSignatureFormat"
      end

      expected = self.signature(
        secret: secret,
        content: content
      )

      unless ActiveSupport::SecurityUtils.secure_compare(
        expected,
        signature
      )
        raise VerificationError, "SignatureVerificationFailed"
      end

      true
    end

    def self.verify!(
      content:,
      signature:,
      secret:,
      collector_code:,
      target_id:,
      platform:,
      configuration_item_id:,
      now: Time.now.utc
    )
      unless content.is_a?(String) &&
             content.bytesize.between?(1, MAXIMUM_BYTES)
        raise VerificationError, "InvalidEvidenceSize"
      end

      unless secret.is_a?(String) && secret.bytesize >= 32
        raise VerificationError, "InvalidCollectorCredential"
      end

      unless signature.is_a?(String) &&
             DIGEST_PATTERN.match?(signature)
        raise VerificationError, "InvalidSignatureFormat"
      end

      expected = self.signature(
        secret: secret,
        content: content
      )

      unless ActiveSupport::SecurityUtils.secure_compare(
        expected,
        signature
      )
        raise VerificationError, "SignatureVerificationFailed"
      end

      payload = JSON.parse(content)

      unless payload.is_a?(Hash)
        raise VerificationError, "InvalidEvidenceEnvelope"
      end

      unless payload["schema_version"] == VERSION &&
             payload["purpose"] == PURPOSE
        raise VerificationError, "UnsupportedEvidenceSchema"
      end

      unless payload["collector_code"] == collector_code &&
             payload["target_id"] == target_id &&
             payload["platform"] == platform &&
             payload["configuration_item_id"] == configuration_item_id
        raise VerificationError, "CollectorScopeMismatch"
      end

      unless UUID_PATTERN.match?(payload["execution_id"].to_s)
        raise VerificationError, "InvalidExecutionIdentity"
      end

      observed_at = Time.iso8601(
        payload.fetch("observed_at")
      )

      age = now - observed_at

      if age.negative?
        raise VerificationError, "FutureDatedEvidence"
      end

      if age > MAXIMUM_AGE_SECONDS
        raise VerificationError, "EvidenceStale"
      end

      unless payload["observations"].is_a?(Array) &&
             payload["observations"].any? &&
             payload["observations"].all? { |row| row.is_a?(Hash) }
        raise VerificationError, "InvalidObservations"
      end

      {
        schema_version: VERSION,
        collector_code: collector_code,
        target_id: target_id,
        configuration_item_id: configuration_item_id,
        platform: platform,
        execution_id: payload.fetch("execution_id"),
        observed_at: observed_at,
        source_sha256: Digest::SHA256.hexdigest(content),
        observations: payload.fetch("observations"),
        signature_verified: true,
        collector_scope_verified: false,
        provenance_verified: false,
        resource_identity_verified: false,
        resource_state_verified: false,
        technical_lifecycle_verified: false,
        automatic_activation_authorised: false
      }
    rescue JSON::ParserError, KeyError, ArgumentError, TypeError
      raise VerificationError, "MalformedEvidenceEnvelope"
    end
  end
end
