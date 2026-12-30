require "securerandom"
require "digest"

module Cmdb
  class Reconciler
    LOCK_ID = 6_202_612_020_001

    SOURCE_ORDER = [
      "Infrastructure",
      "ActiveDirectory",
      "InfrastructureServices",
      "Virtualisation",
      "EnterpriseConfiguration"
    ].freeze

    class IdentityConflict < StandardError; end

    def self.call(dry_run: true)
      new(dry_run: dry_run).call
    end

    def initialize(dry_run:)
      @dry_run = dry_run
      @results = []
    end

    def call
      raise "Development environment required" unless
        Rails.env.development?

      ApplicationRecord.transaction do
        acquire_lock!

        SOURCE_ORDER.each do |system|
          reconcile_system!(system)
        end

        raise ActiveRecord::Rollback if @dry_run
      end

      {
        dry_run: @dry_run,
        systems: @results,
        records_examined: total(:records_examined),
        records_created: total(:records_created),
        records_updated: total(:records_updated),
        records_unchanged: total(:records_unchanged),
        records_skipped: total(:records_skipped),
        records_failed: total(:records_failed),
        source_references_created: total(:references_created),
        merged_source_records: total(:merged_source_records)
      }
    end

    private

    def acquire_lock!
      connection = ApplicationRecord.connection

      acquired = connection.select_value(
        "SELECT pg_try_advisory_xact_lock(#{LOCK_ID})"
      )

      unless acquired == true || acquired == "t"
        raise "Another CMDB reconciliation is running"
      end
    end

    def total(key)
      @results.sum { |result| result.fetch(key, 0) }
    end

    def reconcile_system!(system)
      run = CmdbReconciliationRun.create!(
        execution_identifier: SecureRandom.uuid,
        source_system: system,
        trigger_type: "System",
        status: "Running",
        started_at: Time.current
      )

      counters = {
        records_examined: 0,
        records_created: 0,
        records_updated: 0,
        records_unchanged: 0,
        records_skipped: 0,
        records_failed: 0,
        references_created: 0,
        merged_source_records: 0
      }

      models = CmdbSourceReference::SOURCE_RECORD_TYPES.fetch(
        system
      )

      models.each do |model_name|
        model_name.constantize.find_each(batch_size: 250) do |record|
          counters[:records_examined] += 1

          begin
            result = ApplicationRecord.transaction(
              requires_new: true
            ) do
              reconcile_record!(system, record, run)
            end

            counters[result.fetch(:outcome)] += 1

            counters[:references_created] += 1 if
              result.fetch(:reference_created)

            counters[:merged_source_records] += 1 if
              result.fetch(:merged)

          rescue ClassificationMapper::UnsupportedClassification,
                 IdentityConflict,
                 ActiveRecord::RecordInvalid,
                 ActiveRecord::RecordNotUnique => error

            counters[:records_failed] += 1

            CmdbReconciliationEvent.create!(
              cmdb_reconciliation_run: run,
              severity: "Error",
              event_type: "ReconciliationConflict",
              source_record_type: record.class.name,
              source_record_id: record.id,
              message: "Source record could not be reconciled",
              occurred_at: Time.current,
              details: {
                "error_class" => error.class.name
              }
            )
          end
        end
      end

      status =
        if counters[:records_failed].zero?
          "Successful"
        elsif counters[:records_failed] == counters[:records_examined]
          "Failed"
        else
          "Partial"
        end

      persisted_counters = counters.slice(
        :records_examined,
        :records_created,
        :records_updated,
        :records_unchanged,
        :records_skipped,
        :records_failed
      )

      run.update!(
        **persisted_counters,
        status: status,
        completed_at: Time.current,
        summary: "Enterprise CMDB source reconciliation",
        metadata: {
          "references_created" => counters[:references_created],
          "merged_source_records" => counters[:merged_source_records]
        }
      )

      @results << counters.merge(
        source_system: system,
        status: status,
        execution_identifier: run.execution_identifier
      )
    end

    def reconcile_record!(system, record, run)
      identity = SourceIdentity.call(record)

      classification = CmdbCiType.active.find_by!(
        code: identity.classification
      )

      reference = CmdbSourceReference.find_by(
        source_system: system,
        source_record_type: record.class.name,
        source_record_id: record.id
      )

      item = CmdbConfigurationItem.find_by(
        canonical_key: identity.canonical_key
      )

      if reference &&
         (
           item.nil? ||
           reference.cmdb_configuration_item_id != item.id
         )
        raise IdentityConflict,
              "Existing source mapping differs from canonical identity"
      end

      now = Time.current

      if item.nil?
        item = CmdbConfigurationItem.create!(
          cmdb_ci_type: classification,
          ci_identifier: identifier(identity.canonical_key),
          canonical_key: identity.canonical_key,
          name: identity.name,
          fqdn: identity.fqdn,
          status: "Unknown",
          management_source: "Discovered",
          first_discovered_at: now,
          last_discovered_at: now,
          properties: identity.properties
        )

        CmdbLifecycleEvent.create!(
          cmdb_configuration_item: item,
          event_type: "Discovered",
          new_status: item.status,
          occurred_at: now,
          description: "Initial discovery reconciliation"
        )

        outcome = :records_created

      elsif item.retired?
        outcome = :records_skipped

      elsif item.management_source == "Manual"
        outcome = :records_skipped

      else
        changed = false

        unless identity.merged
          item.assign_attributes(
            name: identity.name,
            fqdn: identity.fqdn
          )

          changed = item.changed?
        end

        item.last_discovered_at = now
        item.save!

        outcome =
          changed ? :records_updated : :records_unchanged
      end

      reference_created = reference.nil?

      reference ||= CmdbSourceReference.new(
        cmdb_configuration_item: item,
        source_system: system,
        source_record_type: record.class.name,
        source_record_id: record.id,
        status: "Active",
        first_seen_at: now
      )

      reference.assign_attributes(
        external_identifier: identity.external_identifier,
        last_seen_at: now,
        last_reconciliation_run: run
      )

      reference.save!

      if reference_created
        CmdbReconciliationEvent.create!(
          cmdb_reconciliation_run: run,
          cmdb_configuration_item: item,
          severity: "Information",
          event_type: "SourceReferenceRegistered",
          source_record_type: record.class.name,
          source_record_id: record.id,
          message: "Discovery source registered",
          occurred_at: now,
          details: {
            "merged_identity" => identity.merged,
            "classification" => identity.classification
          }
        )
      end

      {
        outcome: outcome,
        reference_created: reference_created,
        merged: identity.merged
      }
    end

    def identifier(key)
      "CI-#{Digest::SHA256.hexdigest(key).upcase}"
    end
  end
end
