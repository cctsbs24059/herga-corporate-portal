
# frozen_string_literal: true

module ActiveDirectory
  class DomainControllerReconciliation
    class ReconciliationError < StandardError; end
    class ConfigurationError < ReconciliationError; end
    class IdentityConflictError < ReconciliationError; end
    class InvalidResultError < ReconciliationError; end
    class StaleResultError < ReconciliationError; end
    class PersistenceError < ReconciliationError; end

    GUID_PATTERN =
      /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    MANAGED_ATTRIBUTES = %i[
      hostname
      fqdn
      distinguished_name
      ad_object_guid
      operating_system
      operating_system_version
      read_only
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

      DirectoryDomainController.transaction(
        requires_new: true
      ) do
        # Acquire locks in forest-to-domain order.
        forest = DirectoryForest.lock.find(
          domain.directory_forest_id
        )

        locked_domain = DirectoryDomain.lock.find(
          domain.id
        )

        unless locked_domain.directory_forest_id ==
               forest.id

          raise ConfigurationError,
                "Directory forest association changed"
        end

        unless locked_domain.discovery_ready?
          raise ConfigurationError,
                "Directory discovery is not enabled"
        end

        unless locked_domain.dns_name ==
               discovery_result.domain_name

          raise InvalidResultError,
                "Registered domain identity changed"
        end

        observed_ids = []

        discovery_result.records.each do |record|
          controller, outcome = reconcile_record!(
            locked_domain,
            record,
            discovery_result.discovered_at
          )

          counters.fetch(outcome)

          counters[outcome] += 1

          observed_ids << controller.id
        end

        missing_count = DirectoryDomainController
          .where(directory_domain_id: locked_domain.id)
          .where.not(id: observed_ids)
          .count
      end

      Result.new(
        directory_domain_id: domain.id,
        discovered_count: discovery_result.count,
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
        "Domain controller reconciliation failed: " \
        "#{error.class.name}"
      )

      raise PersistenceError,
            "Domain controller inventory reconciliation failed"
    end

    private

    # ========================================================
    # DISCOVERY RESULT VALIDATION
    # ========================================================

    def validate_result!(result)
      unless result.is_a?(
        DomainControllerDiscovery::Result
      )
        raise InvalidResultError,
              "A valid discovery result is required"
      end

      unless result.directory_domain_id == domain.id &&
             result.domain_name == domain.dns_name

        raise InvalidResultError,
              "Discovery result belongs to another domain"
      end

      unless result.discovered_at.respond_to?(:to_time) &&
             result.discovered_at.respond_to?(:to_i)

        raise InvalidResultError,
              "Discovery timestamp is invalid"
      end

      if result.discovered_at > 5.minutes.from_now
        raise InvalidResultError,
              "Discovery timestamp is in the future"
      end

      unless result.records.is_a?(Array)
        raise InvalidResultError,
              "Discovery records are invalid"
      end

      result.records.each do |record|
        validate_record!(record)
      end

      guids = result.records.map do |record|
        record.object_guid.downcase
      end

      fqdns = result.records.map do |record|
        record.fqdn.downcase
      end

      unless guids.uniq.length == guids.length
        raise InvalidResultError,
              "Duplicate discovery GUID detected"
      end

      unless fqdns.uniq.length == fqdns.length
        raise InvalidResultError,
              "Duplicate discovery hostname detected"
      end

      true
    end

    # ========================================================
    # INDIVIDUAL RECORD VALIDATION
    # ========================================================

    def validate_record!(record)
      unless record.is_a?(
        DomainControllerDiscovery::Record
      )
        raise InvalidResultError,
              "Invalid domain controller discovery record"
      end

      unless record.object_guid.is_a?(String) &&
             GUID_PATTERN.match?(record.object_guid) &&
             record.object_guid !=
               "00000000-0000-0000-0000-000000000000"

        raise InvalidResultError,
              "Invalid domain controller GUID"
      end

      unless record.fqdn.is_a?(String) &&
             DomainConnection::DNS_NAME_PATTERN.match?(
               record.fqdn
             )

        raise InvalidResultError,
              "Invalid domain controller DNS name"
      end

      expected_suffix = ".#{domain.dns_name.downcase}"

      unless record.fqdn.downcase.end_with?(
        expected_suffix
      )
        raise InvalidResultError,
              "Domain controller is outside the registered domain"
      end

      unless record.hostname.is_a?(String) &&
             record.hostname.downcase ==
               record.fqdn.split(".").first.downcase

        raise InvalidResultError,
              "Domain controller hostname mismatch"
      end

      unless record.distinguished_name.is_a?(String) &&
             record.distinguished_name.present?

        raise InvalidResultError,
              "Domain controller distinguished name is missing"
      end

      unless [ true, false ].include?(record.read_only)
        raise InvalidResultError,
              "Domain controller type is invalid"
      end

      true
    end

    # ========================================================
    # RECORD RECONCILIATION
    # ========================================================

    def reconcile_record!(
      locked_domain,
      record,
      discovered_at
    )
      controller = resolve_identity!(
        locked_domain,
        record
      )

      new_record = controller.new_record?

      if controller.last_successful_discovery_at &&
         controller.last_successful_discovery_at >
           discovered_at

        raise StaleResultError,
              "Discovery result predates the current inventory"
      end

      controller.assign_attributes(
        hostname: record.hostname.strip.upcase,
        fqdn: record.fqdn.downcase,
        distinguished_name: record.distinguished_name,
        ad_object_guid: record.object_guid.downcase,
        read_only: record.read_only
      )

      # Missing optional LDAP attributes must not erase
      # previously recorded operating system information.

      if record.operating_system.present?
        controller.operating_system =
          record.operating_system
      end

      if record.operating_system_version.present?
        controller.operating_system_version =
          record.operating_system_version
      end

      if new_record
        controller.status = "Active"
      end

      controller.assign_attributes(
        discovery_status: "Successful",
        last_discovered_at: discovered_at,
        last_successful_discovery_at: discovered_at,
        last_discovery_error: nil
      )

      controller.save!

      # Classify actual persisted managed attribute changes
      # after model validation and normalisation callbacks.
      managed_changes = controller.saved_changes.keys &
        MANAGED_ATTRIBUTES.map(&:to_s)

      outcome =
        if new_record
          :created
        elsif managed_changes.any?
          :updated
        else
          :unchanged
        end

      [ controller, outcome ]
    end

    # ========================================================
    # GLOBAL IDENTITY RESOLUTION
    # ========================================================

    def resolve_identity!(locked_domain, record)
      guid = record.object_guid.downcase
      fqdn = record.fqdn.downcase

      guid_match = DirectoryDomainController
        .lock
        .find_by(ad_object_guid: guid)

      fqdn_match = DirectoryDomainController
        .lock
        .where("LOWER(fqdn) = ?", fqdn)
        .first

      [ guid_match, fqdn_match ].compact.each do |match|
        unless match.directory_domain_id ==
               locked_domain.id

          raise IdentityConflictError,
                "Domain controller identity belongs to another domain"
        end
      end

      if guid_match &&
         fqdn_match &&
         guid_match.id != fqdn_match.id

        raise IdentityConflictError,
              "GUID and hostname resolve to different inventory records"
      end

      if fqdn_match &&
         fqdn_match.ad_object_guid.present? &&
         fqdn_match.ad_object_guid.downcase != guid

        raise IdentityConflictError,
              "Existing hostname has a conflicting directory GUID"
      end

      # Prefer the stable Active Directory object GUID.
      #
      # A matching hostname without a GUID may be adopted
      # only within the same registered directory domain.

      guid_match ||
        fqdn_match ||
        DirectoryDomainController.new(
          directory_domain: locked_domain
        )
    end
  end
end
