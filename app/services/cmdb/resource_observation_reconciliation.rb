require "json"
require "digest"
require "pathname"
require "time"

module Cmdb
  class ResourceObservationReconciliation
    VERSION = "1.0".freeze
    MAXIMUM_AGE_SECONDS = 900

    def initialize(actor:, roles:, directory:, now: Time.current)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise Cmdb::GovernanceAuthorization::AccessDenied,
          "Portal administrator required"
      end

      @directory = Pathname.new(directory).realpath
      @now = now
      @matcher = ResourceObservationMatcher.new
    end

    def call
      scope = read_json("approved_scope.json")
      collections = read_json("collection_results.json")

      payloads = load_payloads(collections)

      verifier = SourceIdentityVerification.new

      rows = scope.fetch("resources").map do |row|
        item = CmdbConfigurationItem.find(
          row.fetch("configuration_item_id")
        )

        reference = CmdbSourceReference.find(
          row.fetch("source_reference_id")
        )

        identity = verifier.call(
          configuration_item: item,
          reference: reference
        )

        raise "Source identity changed: #{item.id}" unless
          identity[:source_identity_verified] == true

        raise "Source reference changed" unless
          reference.source_record_type ==
            row.fetch("source_record_type") &&
          reference.source_record_id ==
            row.fetch("source_record_id") &&
          reference.external_identifier ==
            row.fetch("external_identifier") &&
          item.canonical_key == row.fetch("canonical_key")

        record = reference.source_record

        if row["host"].present?
          asset = InfrastructureAsset.find(
            row.fetch("infrastructure_asset_id")
          )

          raise "Hosting identity changed" unless
            record.infrastructure_asset_id == asset.id &&
            asset.status == "Active" &&
            asset.fqdn.to_s.strip.downcase ==
              row.fetch("host").downcase
        end

        if row.key?("resource_key")
          raise "Resource key changed" unless
            record.resource_key == row["resource_key"]
        end

        if row.key?("parent_key")
          raise "Parent identity changed" unless
            record.parent_key == row["parent_key"]
        end

        key =
          if row["directory_kind"].present?
            [ row["directory_kind"], row["directory_name"] ]
          else
            [ "Host", row["host"] ]
          end

        evidence = payloads[key]

        match = @matcher.call(
          row: row,
          payload: evidence && evidence.fetch(:payload)
        )

        timestamp = parse_time(match[:observed_at])

        age =
          timestamp && (@now.to_time - timestamp)

        current =
          age.present? &&
          age.between?(0, MAXIMUM_AGE_SECONDS)

        blockers = []

        blockers << match[:classification] unless
          match[:classification] == "ExactResourceMatch"

        blockers << "EvidenceMissing" unless timestamp
        blockers << "EvidenceFutureDated" if age && age.negative?
        blockers << "EvidenceStale" if
          age && age > MAXIMUM_AGE_SECONDS

        # The accepted collection has verified local hashes,
        # but no independently authenticated collector signature.
        blockers << "EvidenceProvenanceUnverified"
        blockers << "TechnicalStateVerificationPending"

        {
          configuration_item_id: item.id,
          configuration_item_name: item.name,
          lifecycle_status: item.status,
          source_record_type: reference.source_record_type,
          source_record_id: reference.source_record_id,
          source_reference_id: reference.id,
          resource_type: row["resource_type"],
          host: row["host"],
          directory_name: row["directory_name"],
          provider: match[:provider],
          classification: match[:classification],
          matched_count: match[:matched_count],
          source_identity_verified: true,
          raw_evidence_digest_verified: evidence.present?,
          source_sha256: evidence && evidence[:sha256],
          execution_id: evidence && evidence[:execution_id],
          observed_at: timestamp&.iso8601,
          current_observation: current == true,
          provenance_verified: false,
          technical_lifecycle_verified: false,
          eligible_for_activation_review: false,
          automatic_activation_authorised: false,
          blockers: blockers.uniq
        }
      end

      expected_ids = CmdbServiceDependency.distinct.pluck(
        :cmdb_configuration_item_id
      ).sort

      actual_ids = rows.map do |row|
        row.fetch(:configuration_item_id)
      end.sort

      raise "Resource scope mismatch" unless
        actual_ids == expected_ids

      {
        policy_version: VERSION,
        generated_at: @now.iso8601,
        summary: {
          resources_assessed: rows.size,
          exact_resource_matches: rows.count do |row|
            row[:classification] == "ExactResourceMatch"
          end,
          current_observations: rows.count do |row|
            row[:current_observation]
          end,
          classification_distribution:
            rows.map { |row| row[:classification] }.tally.sort.to_h,
          blocker_distribution:
            rows.flat_map { |row| row[:blockers] }.tally.sort.to_h,
          eligible_for_activation_review: 0,
          automatic_activation_authorised: false,
          automatic_dependency_approval_authorised: false
        },
        resources: rows
      }
    end

    private

    def read_json(filename)
      JSON.parse(@directory.join(filename).read)
    end

    def parse_time(value)
      return nil if value.blank?
      Time.iso8601(value)
    rescue ArgumentError
      nil
    end

    def load_payloads(collections)
      payloads = {}
      execution_ids = []

      collections.each do |entry|
        execution_id = entry.fetch("execution_id")

        raise "Duplicate execution identity" if
          execution_ids.include?(execution_id)

        execution_ids << execution_id

        next unless entry["status"] == "Collected"

        filename = entry.fetch("file")

        unless filename.match?(
          /\A(?:Host|Forest|Domain)_[a-f0-9-]{36}\.json\z/
        )
          raise "Invalid evidence filename"
        end

        evidence_root = @directory.join("evidence").realpath
        path = evidence_root.join(filename).realpath

        raise "Evidence path escaped workspace" unless
          path.dirname == evidence_root

        raw = path.binread
        digest = Digest::SHA256.hexdigest(raw)

        raise "Evidence digest mismatch" unless
          digest == entry.fetch("sha256")

        payload = JSON.parse(raw)

        raise "Unsupported evidence schema" unless
          payload["schema_version"] == 1

        raise "Execution identity mismatch" unless
          payload["execution_id"] == execution_id

        actual =
          if entry["kind"] == "Host"
            payload["actual_host"]
          else
            payload["actual_identity"]
          end

        raise "Collection identity mismatch" unless
          actual.to_s.downcase ==
            entry.fetch("identity").downcase

        key = [ entry.fetch("kind"), entry.fetch("identity") ]

        raise "Duplicate collection target" if payloads.key?(key)

        payloads[key] = {
          payload: payload,
          sha256: digest,
          execution_id: execution_id
        }
      end

      payloads
    end
  end
end
