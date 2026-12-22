# frozen_string_literal: true

module ActiveDirectory
  class ForestRegistration
    class RegistrationError < StandardError; end

    FOREST_NAME = "herga.net".freeze

    FOREST_ATTRIBUTES = {
      name: FOREST_NAME,
      root_domain: FOREST_NAME,
      display_name: "HERGA Enterprise Forest",
      functional_level: "Windows2016",
      status: "Active",
      discovery_status: "Pending",
      discovery_enabled: false,
      description: "Primary HERGA enterprise Active Directory forest."
    }.freeze

    DOMAIN_DEFINITIONS = [
      {
        dns_name: "herga.net",
        netbios_name: "HERGA",
        display_name: "HERGA Root Domain",
        domain_type: "Root",
        parent_dns_name: nil,
        distinguished_name: "DC=herga,DC=net",
        pdc_emulator: "csi.herga.net"
      },
      {
        dns_name: "ent-home-rs.herga.net",
        netbios_name: "ENT-HOME-RS",
        display_name: "HERGA Enterprise Home Resources",
        domain_type: "Child",
        parent_dns_name: "herga.net",
        distinguished_name: "DC=ent-home-rs,DC=herga,DC=net",
        pdc_emulator: "resourcesh-rtdom.ent-home-rs.herga.net"
      },
      {
        dns_name: "ent-office.herga.net",
        netbios_name: "ENT-OFFICE",
        display_name: "HERGA Enterprise Office",
        domain_type: "Child",
        parent_dns_name: "herga.net",
        distinguished_name: "DC=ent-office,DC=herga,DC=net",
        pdc_emulator: "office-ltp01.ent-office.herga.net"
      },
      {
        dns_name: "university.ent-office.herga.net",
        netbios_name: "UNIVERSITY",
        display_name: "HERGA University",
        domain_type: "Child",
        parent_dns_name: "ent-office.herga.net",
        distinguished_name: "DC=university,DC=ent-office,DC=herga,DC=net",
        pdc_emulator: "uni01.university.ent-office.herga.net"
      }
    ].map(&:freeze).freeze

    def initialize(logger: Rails.logger)
      @logger = logger
    end

    # ========================================================
    # REGISTRATION EXECUTION
    # ========================================================

    def call
      result = {
        forest: nil,
        forests_created: 0,
        forests_existing: 0,
        domains_created: 0,
        domains_existing: 0,
        domains: []
      }

      ActiveRecord::Base.transaction do
        forest = register_forest(result)

        registered_domains = {}

        DOMAIN_DEFINITIONS.each do |definition|
          domain = register_domain(
            forest: forest,
            definition: definition,
            registered_domains: registered_domains,
            result: result
          )

          registered_domains[domain.dns_name] = domain
          result[:domains] << domain
        end

        validate_registration!(
          forest,
          registered_domains
        )

        result[:forest] = forest
      end

      log_information(
        "HERGA enterprise forest registration completed"
      )

      result

    rescue ActiveRecord::RecordInvalid,
           ActiveRecord::RecordNotUnique,
           RegistrationError => error

      @logger.error(
        "[ForestRegistration] Registration failed: #{error.message}"
      )

      raise RegistrationError, error.message
    end

    private

    # ========================================================
    # FOREST REGISTRATION
    # ========================================================

    def register_forest(result)
      forest = DirectoryForest
               .where("LOWER(name) = ?", FOREST_NAME)
               .lock
               .first

      if forest
        validate_existing_forest!(forest)

        result[:forests_existing] += 1

        log_information(
          "Existing forest retained: #{forest.name}"
        )

        return forest
      end

      forest = DirectoryForest.create!(
        FOREST_ATTRIBUTES
      )

      result[:forests_created] += 1

      log_information(
        "Forest registered: #{forest.name}"
      )

      forest
    end

    # ========================================================
    # DOMAIN REGISTRATION
    # ========================================================

    def register_domain(
      forest:,
      definition:,
      registered_domains:,
      result:
    )
      parent_dns_name = definition[:parent_dns_name]

      parent_domain =
        if parent_dns_name.present?
          registered_domains.fetch(parent_dns_name) do
            raise RegistrationError,
                  "Parent domain not registered: #{parent_dns_name}"
          end
        end

      domain = DirectoryDomain
               .where(
                 "LOWER(dns_name) = ?",
                 definition[:dns_name]
               )
               .lock
               .first

      if domain
        validate_existing_domain!(
          domain: domain,
          forest: forest,
          parent_domain: parent_domain,
          definition: definition
        )

        result[:domains_existing] += 1

        log_information(
          "Existing domain retained: #{domain.dns_name}"
        )

        return domain
      end

      attributes = definition.except(
        :parent_dns_name
      ).merge(
        directory_forest: forest,
        parent_domain: parent_domain,
        functional_level: "Windows2016",
        status: "Active",
        discovery_status: "Pending",
        discovery_enabled: false
      )

      domain = DirectoryDomain.create!(
        attributes
      )

      result[:domains_created] += 1

      log_information(
        "Domain registered: #{domain.dns_name}"
      )

      domain
    end

    # ========================================================
    # EXISTING RECORD PROTECTION
    # ========================================================

    def validate_existing_forest!(forest)
      unless forest.root_domain == FOREST_NAME
        raise RegistrationError,
              "Existing forest has an inconsistent root domain"
      end

      unless forest.active?
        raise RegistrationError,
              "Existing forest is not active"
      end
    end

    def validate_existing_domain!(
      domain:,
      forest:,
      parent_domain:,
      definition:
    )
      unless domain.directory_forest_id == forest.id
        raise RegistrationError,
              "Domain belongs to another forest: #{domain.dns_name}"
      end

      unless domain.parent_domain_id == parent_domain&.id
        raise RegistrationError,
              "Domain hierarchy conflict: #{domain.dns_name}"
      end

      unless domain.domain_type == definition[:domain_type]
        raise RegistrationError,
              "Domain classification conflict: #{domain.dns_name}"
      end

      unless domain.netbios_name == definition[:netbios_name]
        raise RegistrationError,
              "Domain NetBIOS identity conflict: #{domain.dns_name}"
      end

      unless domain.active?
        raise RegistrationError,
              "Existing domain is not active: #{domain.dns_name}"
      end
    end

    # ========================================================
    # REGISTRATION INTEGRITY
    # ========================================================

    def validate_registration!(
      forest,
      registered_domains
    )
      expected_domains = DOMAIN_DEFINITIONS.map do |definition|
        definition[:dns_name]
      end.sort

      actual_domains = registered_domains.keys.sort

      unless actual_domains == expected_domains
        raise RegistrationError,
              "Registered domain inventory is incomplete"
      end

      root = registered_domains.fetch(FOREST_NAME)

      unless root.root_domain?
        raise RegistrationError,
              "Forest root classification is invalid"
      end

      unless root.directory_forest_id == forest.id
        raise RegistrationError,
              "Forest root association is invalid"
      end

      university = registered_domains.fetch(
        "university.ent-office.herga.net"
      )

      unless university.hierarchy_depth == 2
        raise RegistrationError,
              "Nested domain hierarchy is invalid"
      end
    end

    # ========================================================
    # LOGGING
    # ========================================================

    def log_information(message)
      @logger.info(
        "[ForestRegistration] #{message}"
      )
    end
  end
end
