# frozen_string_literal: true

require "set"

module EnterpriseIntegration
  class SourceIdentity
    BATCH_SIZE = 500
    EXCEPTION_LIMIT = 50

    STATES = %w[
      Resolved
      MissingRecord
      UnapprovedSource
      InvalidIdentifier
      InactiveReference
    ].freeze

    def self.call
      new.call
    end

    def self.for_configuration_item(id)
      new.call(
        CmdbSourceReference.where(
          cmdb_configuration_item_id: id
        )
      )
    end

    def call(scope = CmdbSourceReference.all)
      totals = empty_counts
      systems = {}
      exceptions = []

      scope.reorder(nil).find_in_batches(
        batch_size: BATCH_SIZE
      ) do |batch|
        assess_batch(batch).each do |result|
          state = result.fetch(:resolution)
          system = result.fetch(:source_system)

          systems[system] ||= empty_counts

          totals[state] += 1
          systems[system][state] += 1

          if %w[
            MissingRecord
            UnapprovedSource
            InvalidIdentifier
          ].include?(state) &&
             exceptions.length < EXCEPTION_LIMIT

            exceptions << result
          end
        end
      end

      population = totals.values.sum

      eligible = population -
        totals.fetch("InactiveReference")

      exception_count =
        totals.fetch("MissingRecord") +
        totals.fetch("UnapprovedSource") +
        totals.fetch("InvalidIdentifier")

      {
        total: population,
        eligible: eligible,
        resolved: totals.fetch("Resolved"),
        unresolved: exception_count,
        inactive: totals.fetch("InactiveReference"),
        coverage_percentage: eligible.zero? ? nil :
          (totals.fetch("Resolved") * 100.0 / eligible).round(2),
        states: totals,
        systems: systems.sort.to_h,
        exceptions: exceptions,
        exceptions_truncated: exception_count > exceptions.length,
        exception_limit: EXCEPTION_LIMIT,
        identity_scope: "Registered source record existence",
        read_only: true
      }
    end

    def assess_batch(references)
      approved = references.select do |reference|
        reference.status == "Active" &&
          reference.approved_source? &&
          valid_identifier?(reference.source_record_id)
      end

      existing = {}

      approved.group_by(&:source_record_type).each do |type, group|
        ids = group.map(&:source_record_id).map(&:to_i).uniq

        existing[type] = type.constantize
          .where(id: ids)
          .pluck(:id)
          .map(&:to_i)
          .to_set
      end

      references.map do |reference|
        resolution = classify(reference, existing)

        {
          reference_id: reference.id,
          configuration_item_id:
            reference.cmdb_configuration_item_id,
          source_system: reference.source_system.to_s,
          source_record_type: reference.source_record_type.to_s,
          source_record_id: reference.source_record_id,
          reference_status: reference.status,
          resolution: resolution
        }
      end
    end

    private

    def empty_counts
      STATES.index_with(0)
    end

    def valid_identifier?(value)
      value.to_s.match?(/\A[1-9][0-9]{0,18}\z/) &&
        value.to_i <= 9_223_372_036_854_775_807
    end

    def classify(reference, existing)
      unless reference.status == "Active"
        return "InactiveReference"
      end

      unless reference.approved_source?
        return "UnapprovedSource"
      end

      unless valid_identifier?(reference.source_record_id)
        return "InvalidIdentifier"
      end

      if existing.fetch(
        reference.source_record_type,
        Set.new
      ).include?(reference.source_record_id.to_i)

        "Resolved"
      else
        "MissingRecord"
      end
    end
  end
end
