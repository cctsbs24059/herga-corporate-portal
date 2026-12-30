module Cmdb
  class RelationshipReconciler
    SOURCE_SYSTEM = "CmdbRelationshipDiscovery"

    # Share the WP2 advisory lock to prevent overlap
    # with canonical CI reconciliation.
    LOCK_ID = Reconciler::LOCK_ID

    def self.call(dry_run: true)
      new(dry_run: dry_run).call
    end

    def initialize(dry_run:)
      @dry_run = dry_run
    end

    def call
      raise "Development environment required" unless
        Rails.env.development?

      result = nil

      ApplicationRecord.transaction do
        acquire_lock!

        discovery = RelationshipDiscovery.call

        types = CmdbRelationshipType.active.index_by(&:code)

        counters = {
          created: 0,
          updated: 0,
          unchanged: 0,
          protected: 0
        }

        discovered_keys = []

        discovery.relationships.each do |candidate|
          type = types.fetch(
            candidate.fetch(:relationship_type)
          )

          key = {
            source_ci_id: candidate.fetch(:source_ci_id),
            target_ci_id: candidate.fetch(:target_ci_id),
            cmdb_relationship_type_id: type.id
          }

          discovered_keys << key.values

          relationship = CmdbRelationship.find_by(key)

          if relationship &&
             (
               relationship.source_system != SOURCE_SYSTEM ||
               relationship.status != "Active"
             )

            counters[:protected] += 1
            next
          end

          now = Time.current

          metadata = {
            "discovery_family" => candidate.fetch(:family),
            "evidence" => candidate.fetch(:evidence).sort_by do |entry|
              [
                entry.fetch("source_record_type"),
                entry.fetch("source_record_id"),
                entry.fetch("rule")
              ]
            end,
            "evidence_basis" => "SourceAssociation",
            "automatic_retirement" => false
          }

          if relationship.nil?
            CmdbRelationship.create!(
              **key,
              source_system: SOURCE_SYSTEM,
              status: "Active",
              first_observed_at: now,
              last_observed_at: now,
              description: "Discovered enterprise CI relationship",
              metadata: metadata
            )

            counters[:created] += 1
          else
            previous_metadata = relationship.metadata

            relationship.metadata =
              previous_metadata.merge(metadata)

            changed = relationship.changed?

            relationship.last_observed_at = now
            relationship.save!

            counters[
              changed ? :updated : :unchanged
            ] += 1
          end
        end

        current_keys = discovered_keys.to_set

        previously_discovered =
          CmdbRelationship.where(
            source_system: SOURCE_SYSTEM
          ).pluck(
            :source_ci_id,
            :target_ci_id,
            :cmdb_relationship_type_id
          )

        missing = previously_discovered.count do |key|
          !current_keys.include?(key)
        end

        result = {
          dry_run: @dry_run,
          candidates: discovery.relationships.size,
          exceptions: discovery.exceptions,
          discovery_statistics: discovery.statistics,
          families: discovery.relationships.group_by do |candidate|
            candidate.fetch(:family)
          end.transform_values(&:size),
          missing_from_current_evidence: missing
        }.merge(counters)

        raise ActiveRecord::Rollback if @dry_run
      end

      result
    end

    private

    def acquire_lock!
      acquired = ApplicationRecord.connection.select_value(
        "SELECT pg_try_advisory_xact_lock(#{LOCK_ID})"
      )

      unless acquired == true || acquired == "t"
        raise "Another CMDB reconciliation is running"
      end
    end
  end
end
