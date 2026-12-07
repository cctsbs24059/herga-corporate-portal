require "digest"
require "json"

module Cmdb
  class MicrosoftLifecycleVerification
    PROFILES = {
      "WINDOWS-ENTERPRISE" => "Windows",
      "HYPERV-ENTERPRISE" => "HyperV"
    }.freeze

    def initialize(actor:, roles:, now: Time.current)
      @actor = actor
      @roles = roles
      @now = now

      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def call(configuration_item_ids: nil)
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      targets = EnterpriseMonitoringTarget
        .joins(:enterprise_monitoring_profile)
        .where(active: true)
        .where(
          enterprise_monitoring_profiles: {
            active: true,
            monitoring_type: "Telemetry",
            code: PROFILES.keys
          }
        )
        .includes(:enterprise_monitoring_profile)
        .order(:id)

      if configuration_item_ids
        targets = targets.where(
          cmdb_configuration_item_id: configuration_item_ids
        )
      end

      groups = targets.to_a.group_by(
        &:cmdb_configuration_item_id
      )

      groups.map do |ci_id, monitoring_targets|
        item = CmdbConfigurationItem.find(ci_id)

        references = CmdbSourceReference.where(
          cmdb_configuration_item_id: ci_id,
          status: "Active"
        ).order(:id).to_a

        identities = references.map do |reference|
          verify_reference(item, reference)
        end

        assets = references.select do |reference|
          reference.source_system == "Infrastructure" &&
            reference.source_record_type == "InfrastructureAsset"
        end

        asset = if assets.size == 1
          InfrastructureAsset.find_by(
            id: assets.first.source_record_id
          )
        end

        authoritative_asset =
          asset.present? &&
          asset.status == "Active" &&
          asset.ad_enabled != false &&
          asset.fqdn.present? &&
          item.fqdn.present? &&
          normalise(asset.fqdn) == normalise(item.fqdn)

        evidence = monitoring_targets.map do |target|
          verify_target(target)
        end

        decision = LifecycleActivationPolicy.assess(
          lifecycle_status: item.status,
          retired: item.retired_at.present?,
          identity_verified:
            identities.any? &&
            identities.all? { |row| row[:verified] },
          authoritative_asset: authoritative_asset,
          current_evidence:
            evidence.any? &&
            evidence.all? { |row| row[:current] },
          conflicting_evidence:
            identities.any? { |row| !row[:verified] } ||
            assets.size != 1
        )

        row = {
          configuration_item_id: item.id,
          name: item.name,
          fqdn: item.fqdn,
          canonical_key: item.canonical_key,
          lifecycle_status: item.status,
          ci_updated_at: item.updated_at,
          source_identities: identities,
          infrastructure_asset_id: asset&.id,
          asset_updated_at: asset&.updated_at,
          monitoring_evidence: evidence
        }.merge(decision)

        row[:review_digest] = Digest::SHA256.hexdigest(
          JSON.generate(row)
        )

        row
      end.sort_by { |row| row[:configuration_item_id] }
    end

    private

    def normalise(value)
      value.to_s.strip.downcase.delete_suffix(".")
    end

    def verify_reference(item, reference)
      permitted = CmdbSourceReference::SOURCE_RECORD_TYPES
        .fetch(reference.source_system, [])

      unless permitted.include?(reference.source_record_type)
        return {
          reference_id: reference.id,
          verified: false,
          reason: "Unsupported source contract"
        }
      end

      model = reference.source_record_type.safe_constantize

      unless model.is_a?(Class) && model < ApplicationRecord
        return {
          reference_id: reference.id,
          verified: false,
          reason: "Source model unavailable"
        }
      end

      record = model.find_by(id: reference.source_record_id)

      unless record
        return {
          reference_id: reference.id,
          verified: false,
          reason: "Source record missing"
        }
      end

      identity = SourceIdentity.call(record)

      retired =
        record.respond_to?(:retired_at) &&
        record.retired_at.present?

      excluded =
        record.respond_to?(:status) &&
        %w[retired inactive deleted disabled decommissioned]
          .include?(record.status.to_s.downcase)

      verified =
        normalise(identity.canonical_key) ==
          normalise(item.canonical_key) &&
        !retired &&
        !excluded

      {
        reference_id: reference.id,
        source_system: reference.source_system,
        source_record_type: reference.source_record_type,
        source_record_id: reference.source_record_id,
        canonical_key: identity.canonical_key,
        source_updated_at: record.updated_at,
        verified: verified,
        reason: verified ? "Canonical identity matched" :
          "Identity or source lifecycle conflict"
      }
    end

    def verify_target(target)
      profile = target.enterprise_monitoring_profile
      platform = PROFILES.fetch(profile.code)

      execution = EnterpriseCollectionExecution.where(
        enterprise_monitoring_target_id: target.id
      ).order(observed_at: :desc, id: :desc).first

      result = {
        target_id: target.id,
        profile_code: profile.code,
        platform: platform,
        current: false
      }

      return result.merge(reason: "No collection execution") unless execution

      collector = EnterpriseMonitoringCollector.find_by(
        id: execution.enterprise_monitoring_collector_id
      )

      result.merge!(
        execution_id: execution.execution_id,
        collection_execution_id: execution.id,
        observed_at: execution.observed_at,
        source_sha256: execution.source_sha256,
        collector_id: collector&.id
      )

      unless collector &&
          collector.active &&
          collector.approved_by_id.present? &&
          collector.approved_at.present? &&
          collector.platform == platform
        return result.merge(
          reason: "Collector approval or platform invalid"
        )
      end

      authorised = EnterpriseCollectorTarget.exists?(
        enterprise_monitoring_collector_id: collector.id,
        enterprise_monitoring_target_id: target.id,
        active: true
      )

      return result.merge(reason: "Collector scope inactive") unless authorised

      observed = execution.observed_at

      unless observed &&
          observed <= @now &&
          observed >= @now - profile.maximum_age_seconds.seconds
        return result.merge(
          reason: "Historical or future-dated evidence"
        )
      end

      samples = EnterpriseTelemetrySample.where(
        enterprise_monitoring_target_id: target.id,
        collector_code: collector.code,
        execution_id: execution.execution_id
      ).to_a

      valid =
        execution.source_sha256.to_s.match?(/\A[0-9a-f]{64}\z/i) &&
        samples.any? &&
        samples.size == execution.sample_count &&
        samples.all? do |sample|
          sample.platform == platform &&
            sample.source_sha256 == execution.source_sha256 &&
            sample.observed_at == observed
        end

      unless valid
        return result.merge(
          reason: "Telemetry evidence integrity mismatch"
        )
      end

      required_metric =
        platform == "Windows" ? "system.uptime" : "vm.count"

      unless samples.any? { |sample| sample.metric_name == required_metric }
        return result.merge(
          reason: "Required platform evidence missing"
        )
      end

      result.merge(
        current: true,
        sample_count: samples.size,
        reason: "Current authorised collection evidence"
      )
    end
  end
end
