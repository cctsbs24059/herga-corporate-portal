module Cmdb
  class LifecycleAssessment
    def initialize(actor:, roles:, now: Time.current)
      @actor = actor
      @roles = roles
      @now = now

      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def call
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      items = CmdbConfigurationItem
        .includes(:cmdb_ci_type)
        .order(:id)
        .to_a

      references = CmdbSourceReference.order(:id).to_a

      grouped = references.group_by(
        &:cmdb_configuration_item_id
      )

      dependencies = CmdbServiceDependency.order(:id).to_a

      dependency_groups = dependencies.group_by(
        &:cmdb_configuration_item_id
      )

      telemetry = EnterpriseMonitoring::TelemetryFreshness
        .new(now: @now)
        .call
        .fetch(:targets)
        .group_by { |row| row.fetch(:configuration_item_id) }

      source_records = load_sources(references)

      rows = items.map do |item|
        evidence = grouped.fetch(item.id, []).map do |reference|
          source = source_records
            .fetch(reference.source_record_type, {})
            .fetch(reference.source_record_id.to_s, nil)

          source_evidence(reference, source)
        end

        assessment = LifecycleEvidencePolicy.assess(
          lifecycle_status: item.status,
          retired: item.retired_at.present?,
          references: evidence,
          telemetry: telemetry.fetch(item.id, []),
          now: @now
        )

        {
          configuration_item_id: item.id,
          ci_identifier: item.ci_identifier,
          name: item.name,
          ci_type: item.cmdb_ci_type.code,
          lifecycle_status: item.status,
          criticality: item.criticality,
          source_reference_count: evidence.size,
          dependency_count:
            dependency_groups.fetch(item.id, []).size,
          source_evidence: evidence
        }.merge(assessment)
      end

      index = rows.index_by do |row|
        row.fetch(:configuration_item_id)
      end

      dependency_rows = dependencies.map do |dependency|
        ci = index[dependency.cmdb_configuration_item_id]

        {
          dependency_id: dependency.id,
          service_id: dependency.cmdb_business_service_id,
          configuration_item_id:
            dependency.cmdb_configuration_item_id,
          dependency_type: dependency.dependency_type,
          dependency_status: dependency.status,
          ci_lifecycle_status: ci&.fetch(:lifecycle_status),
          ci_classification: ci&.fetch(:classification),
          lifecycle_prerequisite_met:
            ci.present? && ci[:lifecycle_status] == "Active",
          automatic_approval_authorised: false
        }
      end

      {
        generated_at: @now,
        policy_version: LifecycleEvidencePolicy::VERSION,
        configuration_items: rows,
        dependencies: dependency_rows,
        summary: {
          configuration_items: rows.size,
          lifecycle_distribution: rows.group_by {
            |row| row[:lifecycle_status]
          }.transform_values(&:size),

          classification_distribution: rows.group_by {
            |row| row[:classification]
          }.transform_values(&:size),

          confidence_distribution: rows.group_by {
            |row| row[:confidence]
          }.transform_values(&:size),

          source_backed_items: rows.count {
            |row| row[:valid_reference_count].positive?
          },

          governance_review_candidates: rows.count {
            |row| row[:governance_review_candidate]
          },

          dependency_records: dependency_rows.size,

          dependencies_with_active_ci: dependency_rows.count {
            |row| row[:lifecycle_prerequisite_met]
          }
        },
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false
      }
    end

    private

    def load_sources(references)
      references.group_by(&:source_record_type).each_with_object({}) do |(type, refs), result|
        next unless LifecycleEvidencePolicy::SOURCE_TYPES.key?(type)

        model = type.safe_constantize

        next unless model.is_a?(Class) && model < ApplicationRecord

        ids = refs.map(&:source_record_id).compact.uniq

        result[type] = model.where(id: ids).index_by do |record|
          record.id.to_s
        end
      end
    end

    def source_evidence(reference, source)
      attributes = source&.attributes || {}

      timestamps = %w[
        observed_at
        last_discovered_at
        last_seen_at
      ].filter_map do |field|
        value = attributes[field]

        next if value.blank?

        begin
          Time.zone.parse(value.to_s)
        rescue ArgumentError, TypeError
          nil
        end
      end

      {
        reference_id: reference.id,
        source_system: reference.source_system,
        source_record_type: reference.source_record_type,
        source_record_id: reference.source_record_id,
        reference_status: reference.status,
        source_exists: source.present?,
        source_status: attributes["status"],
        source_retired: attributes["retired_at"].present?,
        observed_at: timestamps.max
      }
    end
  end
end
