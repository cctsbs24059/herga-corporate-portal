# frozen_string_literal: true

module ActiveDirectory
  class UserReconciliation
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

    NORMALISER = UserAttributeNormalisation
    CLASSIFIER = UserSecurityClassification

    MANAGED_ATTRIBUTES = [
      :ad_object_guid,
      :object_sid,
      *NORMALISER::REQUIRED_TEXT_ATTRIBUTES.keys,
      *NORMALISER::OPTIONAL_TEXT_ATTRIBUTES.keys,
      *NORMALISER::INTEGER_ATTRIBUTES.keys,
      *NORMALISER::FILETIME_ATTRIBUTES.keys,
      *NORMALISER::GENERALISED_TIME_ATTRIBUTES.keys,
      *CLASSIFIER::SECURITY_ATTRIBUTES
    ].uniq.freeze

    REQUIRED_ATTRIBUTES = [
      :ad_object_guid,
      :object_sid,
      :sam_account_name,
      :distinguished_name
    ].freeze

    attr_reader :domain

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

    def call
      started = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      )

      population = normalise_population

      counters = {
        created: 0,
        updated: 0,
        unchanged: 0,
        reactivated: 0,
        retired_preserved: 0
      }

      DirectoryUser.transaction(requires_new: true) do
        domain.lock!

        validate_context!

        existing = domain.directory_users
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
           ActiveRecord::RecordNotUnique => error

      raise ReconciliationError,
            "Directory user persistence rejected: #{error.class.name}",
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

      return unless @discovery_run

      unless @discovery_run.is_a?(DirectoryDiscoveryRun) &&
             @discovery_run.persisted? &&
             @discovery_run.directory_domain_id == domain.id &&
             @discovery_run.directory_forest_id ==
               domain.directory_forest_id

        raise ReconciliationError,
              "Discovery run does not belong to the directory domain"
      end

      @discovery_run.reload

      unless @discovery_run.directory_domain_id == domain.id &&
             @discovery_run.directory_forest_id ==
               domain.directory_forest_id

        raise ReconciliationError,
              "Discovery run does not belong to the directory domain"
      end

      unless @discovery_run.discovery_type == "Users"
        raise ReconciliationError,
              "A Users discovery execution is required"
      end

      unless @discovery_run.running?
        raise ReconciliationError,
              "User reconciliation requires a Running discovery execution"
      end
    end

    # --------------------------------------------------------
    # POPULATION NORMALISATION
    # --------------------------------------------------------

    def normalise_population
      guids = {}
      sids = {}
      accounts = {}
      distinguished_names = {}

      @entries.map do |entry|
        normalised_attributes = NORMALISER.new(
          entry: entry
        ).call

        security_attributes = CLASSIFIER.new(
          entry: entry,
          observed_at: @discovered_at
        ).call

        unless security_attributes.is_a?(Hash) &&
               security_attributes.keys.sort ==
                 CLASSIFIER::SECURITY_ATTRIBUTES.sort &&
               security_attributes.values.all? { |value|
                 value == true || value == false || value.nil?
               }

          raise ReconciliationError,
                "Unexpected security classification contract"
        end

        attributes = normalised_attributes.merge(
          security_attributes
        ).freeze

        validate_attribute_contract!(attributes)
        validate_domain_ownership!(attributes)

        validate_unique!(
          guids,
          attributes.fetch(:ad_object_guid),
          "GUID"
        )

        validate_unique!(
          sids,
          attributes.fetch(:object_sid),
          "SID"
        )

        validate_unique!(
          accounts,
          attributes.fetch(:sam_account_name).downcase,
          "account name"
        )

        validate_unique!(
          distinguished_names,
          attributes.fetch(:distinguished_name).downcase,
          "distinguished name"
        )

        attributes
      end.freeze

    rescue NORMALISER::NormalisationError => error
      raise ReconciliationError,
            "LDAP attribute normalisation rejected: #{error.message}",
            cause: nil

    rescue CLASSIFIER::ClassificationError => error
      raise ReconciliationError,
            "LDAP security classification rejected: #{error.message}",
            cause: nil
    end

    def validate_attribute_contract!(attributes)
      unless attributes.is_a?(Hash) &&
             attributes.keys.sort == MANAGED_ATTRIBUTES.sort

        raise ReconciliationError,
              "Unexpected normalised attribute contract"
      end

      unless REQUIRED_ATTRIBUTES.all? do |attribute|
        attributes[attribute].present?
      end
        raise ReconciliationError,
              "Required identity attribute unavailable"
      end
    end

    def validate_unique!(collection, value, label)
      if collection.key?(value)
        raise ReconciliationError,
              "Duplicate #{label} in discovery population"
      end

      collection[value] = true
    end

    # --------------------------------------------------------
    # DOMAIN OWNERSHIP
    # --------------------------------------------------------

    def validate_domain_ownership!(attributes)
      dn = attributes.fetch(:distinguished_name)

      # Match the complete trailing domain naming context,
      # not merely a suffix shared with a child domain.
      components = dn.split(/(?<!\\),/).map(&:strip)

      domain_components = components.reverse.take_while do |part|
        part.match?(/\ADC=/i)
      end.reverse

      expected = domain.dns_name.split(".").map do |label|
        "DC=#{label}"
      end

      unless domain_components.map(&:downcase) ==
             expected.map(&:downcase)

        raise ReconciliationError,
              "Directory user belongs to another naming context"
      end
    end

    # --------------------------------------------------------
    # NEW DIRECTORY USER
    # --------------------------------------------------------

    def create_record!(attributes, counters)
      record = domain.directory_users.build(
        attributes.merge(
          status: "Active",
          discovery_status: "Successful",
          first_discovered_at: @discovered_at,
          last_discovered_at: @discovered_at,
          last_successful_discovery_at: @discovered_at,
          last_discovery_error: nil
        )
      )

      if @discovery_run
        record.directory_discovery_run = @discovery_run
      end

      record.save!

      counters[:created] += 1
    end

    # --------------------------------------------------------
    # EXISTING DIRECTORY USER
    # --------------------------------------------------------

    def reconcile_existing!(record, attributes, counters)
      validate_observation_order!(record)

      was_missing = record.status == "Missing"
      was_retired = record.status == "Retired"

      record.assign_attributes(attributes)

      if was_missing
        record.status = "Active"
      end

      business_changes = record.changes.keys &
        (MANAGED_ATTRIBUTES.map(&:to_s) + [ "status" ])

      if business_changes.any?
        counters[:updated] += 1
      else
        counters[:unchanged] += 1
      end

      counters[:reactivated] += 1 if was_missing
      counters[:retired_preserved] += 1 if was_retired

      record.first_discovered_at ||= @discovered_at

      record.last_discovered_at = @discovered_at

      record.last_successful_discovery_at = @discovered_at

      record.discovery_status = "Successful"

      record.last_discovery_error = nil

      if @discovery_run
        record.directory_discovery_run = @discovery_run
      end

      record.save! if record.changed?
    end

    def validate_observation_order!(record)
      previous = record.last_discovered_at

      return unless previous

      if previous > @discovered_at
        raise ReconciliationError,
              "Stale directory user observation rejected"
      end
    end
  end
end
