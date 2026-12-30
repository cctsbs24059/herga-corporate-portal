module Cmdb
  class SourceIdentityVerification
    VERSION = "1.0".freeze

    def initialize(identity_resolver: SourceIdentity)
      @identity_resolver = identity_resolver
    end

    def call(configuration_item:, reference:)
      result = {
        configuration_item_id: configuration_item.id,
        source_reference_id: reference.id,
        source_system: reference.source_system,
        source_record_type: reference.source_record_type,
        source_record_id: reference.source_record_id,
        reference_status: reference.status,
        source_record_resolved: false,
        canonical_identity_verified: false,
        external_identity_verified: nil,
        source_identity_verified: false,
        technical_lifecycle_verified: false,
        automatic_activation_authorised: false
      }

      unless reference.cmdb_configuration_item_id == configuration_item.id
        return failure(result, "ReferenceOwnershipMismatch")
      end

      unless reference.status == "Active"
        return failure(result, "InactiveSourceReference")
      end

      unless reference.approved_source?
        return failure(result, "UnsupportedSourceType")
      end

      source = reference.source_record

      unless source
        return failure(result, "SourceRecordMissing")
      end

      result[:source_record_resolved] = true

      source_status = source.respond_to?(:status) ? source.status.to_s : nil

      result[:source_status] = source_status

      if source.respond_to?(:retired_at) && source.retired_at.present?
        return failure(result, "SourceRecordRetired")
      end

      if %w[retired inactive missing decommissioned].include?(source_status.to_s.downcase)
        return failure(result, "SourceRecordInactive")
      end

      identity = @identity_resolver.call(source)

      expected_key = configuration_item.canonical_key.to_s
      actual_key = identity.canonical_key.to_s

      result[:expected_canonical_key] = expected_key
      result[:observed_canonical_key] = actual_key

      if expected_key.blank? || actual_key.blank?
        return failure(result, "CanonicalIdentityUnavailable")
      end

      unless expected_key == actual_key
        return failure(result, "CanonicalIdentityMismatch")
      end

      result[:canonical_identity_verified] = true

      expected_external = if reference.respond_to?(:external_identifier)
        reference.external_identifier.to_s
      else
        ""
      end

      actual_external = identity.external_identifier.to_s

      result[:expected_external_identifier] = expected_external
      result[:observed_external_identifier] = actual_external

      if expected_external.present? && actual_external.present?
        result[:external_identity_verified] =
          expected_external == actual_external

        unless result[:external_identity_verified]
          return failure(result, "ExternalIdentifierMismatch")
        end
      else
        return failure(result, "ExternalIdentityUnavailable")
      end

      result.merge(
        classification: "SourceIdentityVerified",
        source_identity_verified: true
      )
    end

    private

    def failure(result, classification)
      result.merge(
        classification: classification,
        source_identity_verified: false
      )
    end
  end
end
