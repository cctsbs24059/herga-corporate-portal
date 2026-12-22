# frozen_string_literal: true

module ActiveDirectory
  class TrustReconciliation
    class ReconciliationError < StandardError; end
    class ConfigurationError < ReconciliationError; end
    class InvalidResultError < ReconciliationError; end
    class IdentityConflictError < ReconciliationError; end
    class PersistenceError < ReconciliationError; end
    class StaleDiscoveryError < ReconciliationError; end

    MANAGED_ATTRIBUTES = %i[
      target_domain_id
      target_dns_name
      target_netbios_name
      direction
      trust_type
      trust_scope
      trust_attributes
      intra_forest
      transitive
      forest_transitive
      selective_authentication
      sid_filtering_enabled
      distinguished_name
      ad_object_guid
    ].freeze

    Result = Struct.new(
      :directory_domain_id,
      :discovered_count,
      :created_count,
      :updated_count,
      :unchanged_count,
      :missing_count,
      :reconciled_at,
      keyword_init: true
    ) do
      def processed_count
        created_count +
          updated_count +
          unchanged_count
      end
    end

    attr_reader :domain

    def initialize(domain:)
      unless domain.is_a?(DirectoryDomain) &&
             domain.persisted?

        raise ConfigurationError,
              "A registered directory domain is required"
      end

      @domain = domain
    end

    # ========================================================
    # RECONCILIATION ENTRY POINT
    # ========================================================

    def reconcile(discovery_result:)
      validate_result!(discovery_result)

      counters = {
        created: 0,
        updated: 0,
        unchanged: 0
      }

      missing_count = 0

      DirectoryTrust.transaction(requires_new: true) do
        forest = DirectoryForest.lock.find(
          domain.directory_forest_id
        )

        locked_domain = DirectoryDomain.lock.find(
          domain.id
        )

        validate_domain!(
          forest,
          locked_domain,
          discovery_result
        )

        observed_ids = []

        discovery_result.records.sort_by(
          &:target_dns_name
        ).each do |record|
          trust, outcome = reconcile_record!(
            locked_domain,
            record,
            discovery_result.discovered_at
          )

          counters[outcome] += 1
          observed_ids << trust.id
        end

        missing_count = DirectoryTrust
          .where(source_domain_id: locked_domain.id)
          .where.not(id: observed_ids)
          .count
      end

      Result.new(
        directory_domain_id: domain.id,
        discovered_count: discovery_result.records.size,
        created_count: counters.fetch(:created),
        updated_count: counters.fetch(:updated),
        unchanged_count: counters.fetch(:unchanged),
        missing_count: missing_count,
        reconciled_at: Time.current
      ).freeze

    rescue ActiveRecord::RecordInvalid,
           ActiveRecord::RecordNotUnique,
           ActiveRecord::InvalidForeignKey,
           ActiveRecord::RecordNotFound,
           ActiveRecord::Deadlocked,
           ActiveRecord::LockWaitTimeout => error

      Rails.logger.warn(
        "Trust inventory reconciliation failed: " \
        "#{error.class.name}"
      )

      raise PersistenceError,
            "Trust inventory reconciliation failed",
            cause: nil
    end

    private

    # ========================================================
    # DISCOVERY RESULT VALIDATION
    # ========================================================

    def validate_result!(result)
      unless result.is_a?(TrustDiscovery::Result)
        raise InvalidResultError,
              "A valid trust discovery result is required"
      end

      unless result.directory_domain_id == domain.id &&
             result.domain_name == domain.dns_name

        raise InvalidResultError,
              "Discovery result does not match source domain"
      end

      unless result.discovered_at.is_a?(Time) ||
             result.discovered_at.is_a?(ActiveSupport::TimeWithZone)

        raise InvalidResultError,
              "Invalid discovery timestamp"
      end

      if result.discovered_at > Time.current
        raise InvalidResultError,
              "Discovery timestamp cannot be in the future"
      end

      unless result.records.is_a?(Array)
        raise InvalidResultError,
              "Invalid discovery record collection"
      end

      names = []
      guids = []

      result.records.each do |record|
        validate_record!(record)

        names << record.target_dns_name
        guids << record.object_guid
      end

      unless names.uniq.size == names.size
        raise IdentityConflictError,
              "Duplicate trust target identities"
      end

      unless guids.uniq.size == guids.size
        raise IdentityConflictError,
              "Duplicate trust object GUIDs"
      end
    end

    def validate_record!(record)
      unless record.is_a?(TrustDiscovery::Record)
        raise InvalidResultError,
              "Invalid trust discovery record"
      end

      name = record.target_dns_name

      unless name.is_a?(String) &&
             name == name.strip.downcase &&
             name.length.between?(1, 253) &&
             DirectoryTrust::TRUST_TARGET_FORMAT.match?(name) &&
             name.split(".", -1).all? { |label|
               label.length.between?(1, 63) &&
                 !label.start_with?("-") &&
                 !label.end_with?("-")
             }

        raise InvalidResultError,
              "Invalid trust target identity"
      end

      if name == domain.dns_name
        raise InvalidResultError,
              "Trust target cannot reference source domain"
      end

      guid = record.object_guid

      unless guid.is_a?(String) &&
             guid == guid.downcase &&
             DirectoryForest::GUID_FORMAT.match?(guid)

        raise InvalidResultError,
              "Invalid trust object GUID"
      end

      unless record.distinguished_name.is_a?(String) &&
             record.distinguished_name.present?

        raise InvalidResultError,
              "Trust distinguished name is required"
      end

      netbios = record.target_netbios_name

      unless netbios.nil? ||
             (netbios.is_a?(String) &&
              netbios.length <= 15)

        raise InvalidResultError,
              "Invalid target NetBIOS name"
      end

      TrustSecurityAttributes.from_record(record)

    rescue TrustSecurityAttributes::InterpretationError
      raise InvalidResultError,
            "Invalid trust security attributes",
            cause: nil
    end

    def validate_domain!(forest, locked_domain, result)
      unless locked_domain.directory_forest_id == forest.id
        raise ConfigurationError,
              "Directory forest association changed"
      end

      unless locked_domain.discovery_ready?
        raise ConfigurationError,
              "Directory discovery is not enabled"
      end

      unless locked_domain.dns_name == result.domain_name
        raise InvalidResultError,
              "Registered domain identity changed"
      end
    end

    # ========================================================
    # TRUST IDENTITY RESOLUTION
    # ========================================================

    def resolve_trust!(source_domain, record)
      by_guid = DirectoryTrust.lock.find_by(
        ad_object_guid: record.object_guid
      )

      by_name = DirectoryTrust
        .lock
        .where(source_domain_id: source_domain.id)
        .find_by(
          "LOWER(target_dns_name) = ?",
          record.target_dns_name
        )

      if by_guid &&
         by_guid.source_domain_id != source_domain.id

        raise IdentityConflictError,
              "Trust GUID belongs to another source domain"
      end

      if by_guid &&
         by_guid.target_dns_name != record.target_dns_name

        raise IdentityConflictError,
              "Trust GUID references a different target identity"
      end

      if by_guid && by_name && by_guid.id != by_name.id
        raise IdentityConflictError,
              "Trust identity resolution conflict"
      end

      if by_name &&
         by_name.ad_object_guid.present? &&
         by_name.ad_object_guid != record.object_guid

        raise IdentityConflictError,
              "Existing trust has a different object GUID"
      end

      by_guid || by_name || DirectoryTrust.new(
        source_domain: source_domain
      )
    end

    def resolve_target_domain!(
      source_domain,
      record,
      security
    )
      target = DirectoryDomain.find_by(
        dns_name: record.target_dns_name
      )

      return nil unless target

      if target.id == source_domain.id
        raise IdentityConflictError,
              "Trust target references source domain"
      end

      same_forest =
        target.directory_forest_id ==
        source_domain.directory_forest_id

      unless security.intra_forest.nil?
        if security.intra_forest != same_forest
          raise IdentityConflictError,
                "Trust attributes conflict with registered topology"
        end
      end

      # A name match alone does not establish an authoritative
      # forest relationship when classification is uncertain.

      return nil if security.intra_forest.nil?

      target
    end

    # ========================================================
    # RECORD RECONCILIATION
    # ========================================================

    def reconcile_record!(
      source_domain,
      record,
      discovered_at
    )
      security = TrustSecurityAttributes.from_record(
        record
      )

      classification = security.classification

      trust = resolve_trust!(
        source_domain,
        record
      )

      if trust.last_discovered_at.present? &&
         trust.last_discovered_at > discovered_at

        raise StaleDiscoveryError,
              "Discovery result predates existing inventory"
      end

      target = resolve_target_domain!(
        source_domain,
        record,
        security
      )

      if trust.target_domain_id.present? &&
         trust.target_domain_id != target&.id

        raise IdentityConflictError,
              "Existing target association cannot be safely changed"
      end

      new_record = trust.new_record?

      attributes = {
        target_domain_id: target&.id,
        target_dns_name: record.target_dns_name,
        target_netbios_name:
          record.target_netbios_name&.strip&.upcase.presence,
        direction: classification.direction,
        trust_type: classification.trust_type,
        trust_scope: classification.scope,
        distinguished_name: record.distinguished_name.strip,
        ad_object_guid: record.object_guid
      }.merge(
        security.inventory_attributes
      )

      trust.assign_attributes(attributes)

      configuration_changed =
        MANAGED_ATTRIBUTES.any? do |attribute|
          trust.will_save_change_to_attribute?(attribute)
        end

      if new_record
        trust.status = initial_status(
          classification,
          security,
          target
        )
      end

      # Preserve existing administrative lifecycle status,
      # descriptions and notes.

      trust.discovery_status = "Successful"
      trust.last_discovered_at = discovered_at
      trust.last_successful_discovery_at = discovered_at
      trust.last_discovery_error = nil

      trust.save! if trust.new_record? || trust.changed?

      outcome =
        if new_record
          :created
        elsif configuration_changed
          :updated
        else
          :unchanged
        end

      [ trust, outcome ]
    end

    def initial_status(classification, security, target)
      return "Inactive" if classification.direction == "Disabled"

      unless classification.fully_classified? &&
             !security.warnings?

        return "Unconfirmed"
      end

      if security.intra_forest == true && target.nil?
        return "Unconfirmed"
      end

      "Active"
    end
  end
end
