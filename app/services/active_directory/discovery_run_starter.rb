
# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5d.5b - Directory Discovery Run Starter
#
# Responsibilities:
# - Validate registered directory domains.
# - Enforce forest and domain discovery eligibility.
# - Prevent overlapping forest discovery executions.
# - Register controlled discovery execution records.
# - Generate initial discovery lifecycle events.
# - Maintain transactional consistency.
#
# This service does not:
# - Perform LDAP operations.
# - Modify Active Directory.
# - Execute domain controller discovery.
# - Submit background jobs.
# - Modify existing authentication or RBAC controls.
# ============================================================

module ActiveDirectory
  class DiscoveryRunStarter

    DISCOVERY_TYPE = "Domain Controllers".freeze

    TRUST_DISCOVERY_TYPE = "Trusts".freeze
    USER_DISCOVERY_TYPE = "Users".freeze
    GROUP_DISCOVERY_TYPE = "Groups".freeze
    INFRASTRUCTURE_DISCOVERY_TYPE = "Infrastructure".freeze

    SUPPORTED_DISCOVERY_TYPES = [
      DISCOVERY_TYPE,
      TRUST_DISCOVERY_TYPE,
      USER_DISCOVERY_TYPE,
      GROUP_DISCOVERY_TYPE,
      INFRASTRUCTURE_DISCOVERY_TYPE
    ].freeze

    DISCOVERY_COMPONENTS = {
      DISCOVERY_TYPE => "domain_controller_discovery",
      TRUST_DISCOVERY_TYPE => "trust_discovery",
      USER_DISCOVERY_TYPE => "user_discovery",
      GROUP_DISCOVERY_TYPE => "group_discovery",
      INFRASTRUCTURE_DISCOVERY_TYPE => "computer_discovery"
    }.freeze

    REGISTRATION_MESSAGES = {
      DISCOVERY_TYPE => "Domain controller discovery run registered",
      TRUST_DISCOVERY_TYPE => "Trust discovery run registered",
      USER_DISCOVERY_TYPE => "User discovery run registered",
      GROUP_DISCOVERY_TYPE => "Group discovery run registered",
      INFRASTRUCTURE_DISCOVERY_TYPE => "Infrastructure discovery run registered"
    }.freeze

    TRIGGER_TYPES = %w[
      Manual
      Scheduled
      System
    ].freeze

    class StarterError < StandardError; end
    class ConfigurationError < StarterError; end
    class DiscoveryDisabledError < StarterError; end
    class ActiveRunError < StarterError; end
    class RegistrationError < StarterError; end

    # ========================================================
    # INITIALISATION
    # ========================================================

    def initialize(
      domain:,
      initiated_by: nil,
      trigger_type: "Manual",
      discovery_type: DISCOVERY_TYPE
    )
      unless domain.is_a?(DirectoryDomain) && domain.persisted?
        raise ConfigurationError,
              "A registered directory domain is required"
      end

      unless TRIGGER_TYPES.include?(trigger_type)
        raise ConfigurationError,
              "Invalid directory discovery trigger"
      end

      if initiated_by &&
         !(initiated_by.is_a?(User) && initiated_by.persisted?)

        raise ConfigurationError,
              "Invalid discovery initiating user"
      end

      if trigger_type == "Manual" && initiated_by.nil?
        raise ConfigurationError,
              "Manual discovery requires an initiating user"
      end

      unless SUPPORTED_DISCOVERY_TYPES.include?(discovery_type)
        raise ConfigurationError,
              "Invalid directory discovery type"
      end

      @discovery_type = discovery_type.dup.freeze

      @domain_id = domain.id
      @forest_id = domain.directory_forest_id
      @initiated_by_id = initiated_by&.id
      @trigger_type = trigger_type
    end

    # ========================================================
    # DISCOVERY RUN REGISTRATION
    # ========================================================

    def call
      DirectoryDiscoveryRun.transaction(requires_new: true) do

        # Serialise discovery registration at forest level.
        forest = DirectoryForest.lock.find(@forest_id)

        domain = DirectoryDomain.lock.find(@domain_id)

        validate_domain_membership!(forest, domain)

        validate_discovery_eligibility!(forest, domain)

        validate_initiating_user!

        prevent_overlapping_execution!(forest)

        run = register_discovery_run!(forest, domain)

        register_initial_event!(run, domain)

        if @discovery_type == DISCOVERY_TYPE
          DiscoveryStatusSynchronisation.new(forest: forest).call
        end

        run
      end

    rescue ActiveRecord::RecordNotFound
      raise ConfigurationError,
            "Required directory configuration is unavailable"

    rescue ActiveRecord::RecordNotUnique
      raise ActiveRunError,
            "A conflicting discovery registration exists"

    rescue ActiveRecord::RecordInvalid
      raise RegistrationError,
            "Directory discovery registration failed"
    end

    # ========================================================
    # PRIVATE IMPLEMENTATION
    # ========================================================

    private

    # ========================================================
    # FOREST AND DOMAIN MEMBERSHIP
    # ========================================================

    def validate_domain_membership!(forest, domain)
      return if domain.directory_forest_id == forest.id

      raise ConfigurationError,
            "Directory domain does not belong to the selected forest"
    end

    # ========================================================
    # DISCOVERY ELIGIBILITY
    # ========================================================

    def validate_discovery_eligibility!(forest, domain)
      unless forest.discovery_ready?
        raise DiscoveryDisabledError,
              "Forest discovery is not enabled"
      end

      unless domain.discovery_ready?
        raise DiscoveryDisabledError,
              "Domain discovery is not enabled"
      end
    end

    # ========================================================
    # INITIATING USER VALIDATION
    # ========================================================

    def validate_initiating_user!
      return if @initiated_by_id.nil?

      unless User.exists?(@initiated_by_id)
        raise ConfigurationError,
              "Discovery initiating user is unavailable"
      end
    end

    # ========================================================
    # CONCURRENT EXECUTION PREVENTION
    # ========================================================

    def prevent_overlapping_execution!(forest)
      active_run_exists =
        DirectoryDiscoveryRun.active_runs.where(
          directory_forest_id: forest.id
        ).exists?

      return unless active_run_exists

      raise ActiveRunError,
            "An active discovery already exists for this forest"
    end

    # ========================================================
    # DISCOVERY EXECUTION RECORD
    # ========================================================

    def register_discovery_run!(forest, domain)
      DirectoryDiscoveryRun.create!(
        directory_forest: forest,
        directory_domain: domain,
        initiated_by_id: @initiated_by_id,
        discovery_type: @discovery_type,
        trigger_type: @trigger_type,
        status: "Pending",
        metadata: {
          "component" => DISCOVERY_COMPONENTS.fetch(
            @discovery_type
          ),
          "scope" => "domain",
          "domain" => domain.dns_name,
          "forest" => forest.name
        }
      )
    end

    # ========================================================
    # INITIAL DISCOVERY LIFECYCLE EVENT
    # ========================================================

    def register_initial_event!(run, domain)
      run.record_event!(
        severity: "Information",
        event_type: "Lifecycle",
        message: REGISTRATION_MESSAGES.fetch(
          @discovery_type
        ),
        directory_domain: domain,
        object_type: "DirectoryDomain",
        object_identifier: domain.dns_name,
        details: {
          "status" => "Pending",
          "discovery_type" => @discovery_type,
          "trigger_type" => @trigger_type,
          "execution_submitted" => false
        }
      )
    end

  end
end
