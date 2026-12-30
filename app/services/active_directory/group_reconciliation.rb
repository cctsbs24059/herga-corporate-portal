# frozen_string_literal: true

module ActiveDirectory
  class GroupReconciliation
    class ReconciliationError < StandardError; end

    Result = Struct.new(
      :domain_id,
      :discovered,
      :created,
      :updated,
      :unchanged,
      :reactivated,
      :retired_preserved,
      :reconciled_at,
      :duration_seconds,
      keyword_init: true
    )

    NORMALISER = GroupAttributeNormalisation
    CLASSIFIER = GroupSecurityClassification

    LDAP_MANAGED_ATTRIBUTES =
      NORMALISER::NORMALISED_ATTRIBUTES.freeze

    CLASSIFICATION_ATTRIBUTES =
      CLASSIFIER::CLASSIFICATION_ATTRIBUTES

    MANAGED_ATTRIBUTES = (
      LDAP_MANAGED_ATTRIBUTES + CLASSIFICATION_ATTRIBUTES
    ).freeze

    REQUIRED_ATTRIBUTES = %i[
      ad_object_guid
      object_sid
      sam_account_name
      distinguished_name
      group_type
    ].freeze

    attr_reader :domain

    # --------------------------------------------------------
    # VALIDATION-ONLY DISCOVERY CONNECTION
    # --------------------------------------------------------

    class PopulationConnection
      attr_reader :domain_name

      def initialize(domain_name:, entries:)
        @domain_name = domain_name
        @entries = entries
      end

      def search(**_options)
        @entries
      end
    end

    private_constant :PopulationConnection

    # --------------------------------------------------------
    # INITIALISATION
    # --------------------------------------------------------

    def initialize(
      domain:,
      entries:,
      discovery_run: nil,
      discovered_at: Time.current
    )
      @domain = domain
      @entries = entries
      @discovery_run = discovery_run
      @discovered_at = discovered_at

      validate_context!
    end

    # --------------------------------------------------------
    # RECONCILIATION EXECUTION
    # --------------------------------------------------------

    def call
      started = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      )

      domain.reload

      validate_context!

      population = normalise_population

      counters = {
        created: 0,
        updated: 0,
        unchanged: 0,
        reactivated: 0,
        retired_preserved: 0
      }

      validated_domain_name = domain.dns_name.dup

      DirectoryGroup.transaction(requires_new: true) do
        domain.lock!

        validate_context!

        unless domain.dns_name == validated_domain_name
          raise ReconciliationError,
                "Directory domain changed during reconciliation"
        end

        existing = domain.directory_groups
          .lock
          .index_by(&:ad_object_guid)

        population.each do |attributes|
          guid = attributes.fetch(:ad_object_guid)

          record = existing[guid]

          if record
            reconcile_existing!(
              record,
              attributes,
              counters
            )
          else
            create_record!(
              attributes,
              counters
            )
          end
        end
      end

      duration = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      ) - started

      Result.new(
        domain_id: domain.id,
        discovered: population.length,
        created: counters[:created],
        updated: counters[:updated],
        unchanged: counters[:unchanged],
        reactivated: counters[:reactivated],
        retired_preserved: counters[:retired_preserved],
        reconciled_at: Time.current,
        duration_seconds: duration.round(3)
      ).freeze

    rescue ActiveRecord::RecordInvalid,
           ActiveRecord::RecordNotUnique,
           ActiveRecord::RecordNotFound => error

      raise ReconciliationError,
            "Directory group persistence rejected: #{error.class.name}",
            cause: nil

    rescue GroupDiscovery::DiscoveryError,
           NORMALISER::NormalisationError,
           CLASSIFIER::ClassificationError => error

      raise ReconciliationError,
            "Directory group population rejected: #{error.class.name}",
            cause: nil
    end

    private

    # --------------------------------------------------------
    # RECONCILIATION CONTEXT
    # --------------------------------------------------------

    def validate_context!
      unless domain.is_a?(DirectoryDomain) &&
             domain.persisted? &&
             domain.discovery_ready?

        raise ReconciliationError,
              "A discovery-ready directory domain is required"
      end

      unless @entries.is_a?(Array)
        raise ReconciliationError,
              "An LDAP entry collection is required"
      end

      unless @discovered_at.is_a?(Time) ||
             @discovered_at.is_a?(ActiveSupport::TimeWithZone)

        raise ReconciliationError,
              "A valid discovery timestamp is required"
      end

      if @discovered_at > Time.current + 5.minutes
        raise ReconciliationError,
              "Discovery timestamp is in the future"
      end

      if @discovery_run
        @discovery_run.reload

        unless @discovery_run.running? &&
               @discovery_run.discovery_type == "Groups" &&
               @discovery_run.directory_domain_id == domain.id &&
               @discovery_run.directory_forest_id == domain.directory_forest_id
          raise ReconciliationError,
                "Invalid group discovery run"
        end
      end
    end

    # --------------------------------------------------------
    # POPULATION VALIDATION AND NORMALISATION
    # --------------------------------------------------------

    def normalise_population
      connection = PopulationConnection.new(
        domain_name: domain.dns_name,
        entries: @entries
      )

      validated = GroupDiscovery.new(
        domain: domain,
        connection: connection
      ).call

      unless validated.domain_id == domain.id &&
             validated.domain_name == domain.dns_name

        raise ReconciliationError,
              "Validated population domain mismatch"
      end

      validated.entries.map do |entry|
        attributes = NORMALISER.new(
          entry: entry
        ).call

        unless attributes.is_a?(Hash) &&
               attributes.keys.sort == LDAP_MANAGED_ATTRIBUTES.sort

          raise ReconciliationError,
                "Invalid normalised attribute contract"
        end

        unless REQUIRED_ATTRIBUTES.all? do |name|
          !attributes[name].nil?
        end
          raise ReconciliationError,
                "Required group identity attributes are missing"
        end

        classification = CLASSIFIER.new(
          group_type: attributes.fetch(:group_type)
        ).call

        unless classification.is_a?(Hash) &&
               classification.keys.sort == CLASSIFICATION_ATTRIBUTES.sort

          raise ReconciliationError,
                "Invalid group classification contract"
        end

        attributes.merge(classification).freeze
      end.freeze
    end

    # --------------------------------------------------------
    # NEW GROUP REGISTRATION
    # --------------------------------------------------------

    def create_record!(attributes, counters)
      record = domain.directory_groups.new(
        attributes.merge(
          status: "Active",
          discovery_status: "Successful",
          first_discovered_at: @discovered_at,
          last_discovered_at: @discovered_at,
          last_successful_discovery_at: @discovered_at,
          last_discovery_error: nil
        )
      )

      record.directory_discovery_run = @discovery_run if @discovery_run
      record.save!

      counters[:created] += 1
    end

    # --------------------------------------------------------
    # EXISTING GROUP RECONCILIATION
    # --------------------------------------------------------

    def reconcile_existing!(
      record,
      attributes,
      counters
    )
      if record.retired?
        counters[:retired_preserved] += 1
        return
      end

      validate_observation_order!(record)

      was_missing = record.missing?

      managed = attributes.except(
        :ad_object_guid
      )

      record.assign_attributes(managed)

      business_changed = record.has_changes_to_save?

      if was_missing
        record.status = "Active"
      end

      record.assign_attributes(
        discovery_status: "Successful",
        first_discovered_at:
          record.first_discovered_at || @discovered_at,
        last_discovered_at: @discovered_at,
        last_successful_discovery_at: @discovered_at,
        last_discovery_error: nil
      )

      record.directory_discovery_run = @discovery_run if @discovery_run
      record.save! if record.has_changes_to_save?

      if business_changed || was_missing
        counters[:updated] += 1
      else
        counters[:unchanged] += 1
      end

      counters[:reactivated] += 1 if was_missing
    end

    # --------------------------------------------------------
    # OBSERVATION ORDER PROTECTION
    # --------------------------------------------------------

    def validate_observation_order!(record)
      previous = [
        record.first_discovered_at,
        record.last_discovered_at,
        record.last_successful_discovery_at
      ].compact.max

      if previous && @discovered_at < previous
        raise ReconciliationError,
              "Stale group discovery observation rejected"
      end
    end
  end
end
