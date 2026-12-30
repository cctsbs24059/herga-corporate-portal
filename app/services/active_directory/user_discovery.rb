# frozen_string_literal: true

require "net/ldap"
require "set"

module ActiveDirectory
  class UserDiscovery
    class DiscoveryError < StandardError; end
    class ConfigurationError < DiscoveryError; end
    class ResultIntegrityError < DiscoveryError; end

    REQUIRED_ATTRIBUTES = %w[
      objectGUID
      objectSid
      sAMAccountName
      distinguishedName
    ].freeze

    ATTRIBUTES = %w[
      objectGUID
      objectSid
      sAMAccountName
      userPrincipalName
      distinguishedName
      objectClass
      objectCategory
      cn
      name
      displayName
      givenName
      sn
      initials
      department
      company
      title
      manager
      employeeID
      employeeNumber
      mail
      telephoneNumber
      mobile
      physicalDeliveryOfficeName
      streetAddress
      l
      st
      postalCode
      co
      c
      userAccountControl
      msDS-User-Account-Control-Computed
      pwdLastSet
      msDS-UserPasswordExpiryTimeComputed
      accountExpires
      lockoutTime
      badPwdCount
      lastLogon
      lastLogonTimestamp
      logonCount
      whenCreated
      whenChanged
      description
    ].freeze

    Result = Struct.new(
      :domain_id,
      :domain_name,
      :entries,
      :discovered_at,
      :duration_seconds,
      keyword_init: true
    ) do
      def count
        entries.length
      end

      def empty?
        entries.empty?
      end
    end

    attr_reader :domain

    # --------------------------------------------------------
    # INITIALISATION
    # --------------------------------------------------------

    def initialize(domain:, connection: nil)
      unless domain.is_a?(DirectoryDomain) &&
             domain.persisted?

        raise ConfigurationError,
              "A registered directory domain is required"
      end

      @domain = domain

      @connection = connection ||
        ActiveDirectory::DomainConnection.new(
          domain: domain
        )

      unless @connection.respond_to?(:search) &&
             @connection.respond_to?(:domain_name)

        raise ConfigurationError,
              "Invalid directory connection interface"
      end
    end

    # --------------------------------------------------------
    # READ-ONLY USER DISCOVERY
    # --------------------------------------------------------

    def call
      started_at = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      )

      validate_discovery_eligibility!

      entries = @connection.search(
        filter: user_filter,
        attributes: ATTRIBUTES,
        scope: Net::LDAP::SearchScope_WholeSubtree,
        size: 0
      )

      validate_result!(entries)

      elapsed = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      ) - started_at

      Result.new(
        domain_id: domain.id,
        domain_name: domain.dns_name,
        entries: entries.freeze,
        discovered_at: Time.current,
        duration_seconds: elapsed.round(3)
      ).freeze
    end

    private

    # --------------------------------------------------------
    # DISCOVERY BOUNDARY
    # --------------------------------------------------------

    def validate_discovery_eligibility!
      domain.reload

      unless domain.discovery_ready?
        raise ConfigurationError,
              "Directory user discovery is not enabled"
      end

      unless @connection.domain_name.to_s.casecmp?(
        domain.dns_name.to_s
      )

        raise ConfigurationError,
              "Directory connection domain mismatch"
      end
    end

    # --------------------------------------------------------
    # LDAP USER OBJECT FILTER
    # --------------------------------------------------------

    def user_filter
      Net::LDAP::Filter.eq(
        "objectCategory", "person"
      ) &
        Net::LDAP::Filter.eq(
          "objectClass", "user"
        )
    end

    # --------------------------------------------------------
    # RESULT INTEGRITY
    # --------------------------------------------------------

    def validate_result!(entries)
      unless entries.is_a?(Array)
        raise ResultIntegrityError,
              "Invalid LDAP user result collection"
      end

      seen_guids = Set.new
      seen_sids = Set.new
      seen_dns = Set.new
      seen_accounts = Set.new

      entries.each_with_index do |entry, index|
        position = index + 1

        unless entry.is_a?(Net::LDAP::Entry)
          raise ResultIntegrityError,
                "Invalid LDAP entry at position #{position}"
        end

        guid = required_value!(
          entry, :objectguid, position
        )

        sid = required_value!(
          entry, :objectsid, position
        )

        account = required_value!(
          entry, :samaccountname, position
        )

        dn = required_value!(
          entry, :distinguishedname, position
        )

        validate_guid!(guid, position)
        validate_sid!(sid, position)
        validate_dn!(dn, position)
        validate_object_class!(entry, position)

        register_unique!(
          seen_guids,
          guid.b,
          "GUID",
          position
        )

        register_unique!(
          seen_sids,
          sid.b,
          "SID",
          position
        )

        register_unique!(
          seen_dns,
          dn.downcase,
          "distinguished name",
          position
        )

        register_unique!(
          seen_accounts,
          account.downcase,
          "account name",
          position
        )
      end

      true
    end

    # --------------------------------------------------------
    # MANDATORY SINGLE-VALUED ATTRIBUTES
    # --------------------------------------------------------

    def required_value!(entry, attribute, position)
      values = Array(entry[attribute])

      unless values.length == 1 &&
             values.first.is_a?(String) &&
             !values.first.empty?

        raise ResultIntegrityError,
              "Missing or invalid #{attribute} at position #{position}"
      end

      value = values.first

      unless [ :objectguid, :objectsid ].include?(attribute)
        unless value.valid_encoding? &&
               !value.strip.empty? &&
               !value.include?("\x00")

          raise ResultIntegrityError,
                "Invalid #{attribute} at position #{position}"
        end
      end

      value
    end

    # --------------------------------------------------------
    # BINARY GUID VALIDATION
    # --------------------------------------------------------

    def validate_guid!(guid, position)
      unless guid.bytesize == 16 &&
             guid.bytes.any? { |byte| byte != 0 }

        raise ResultIntegrityError,
              "Invalid object GUID at position #{position}"
      end
    end

    # --------------------------------------------------------
    # BINARY SID STRUCTURAL VALIDATION
    # --------------------------------------------------------

    def validate_sid!(sid, position)
      revision = sid.getbyte(0)
      subauthority_count = sid.getbyte(1)

      valid =
        revision == 1 &&
        subauthority_count &&
        subauthority_count.between?(1, 15) &&
        sid.bytesize == 8 + (4 * subauthority_count)

      unless valid
        raise ResultIntegrityError,
              "Invalid object SID at position #{position}"
      end
    end

    # --------------------------------------------------------
    # DOMAIN NAMING CONTEXT BOUNDARY
    # --------------------------------------------------------

    def validate_dn!(dn, position)
      expected_components = domain.dns_name
        .to_s
        .downcase
        .split(".")
        .map { |label| "dc=#{label}" }

      actual_components = dn
        .scan(/(?:\A|(?<!\\),)\s*dc=([^,]+)/i)
        .flatten
        .map { |label| "dc=#{label.strip.downcase}" }

      expected_suffix = ",#{expected_components.join(",")}"

      unless actual_components == expected_components &&
             dn.downcase.end_with?(expected_suffix)

        raise ResultIntegrityError,
              "User naming context mismatch at position #{position}"
      end
    end

    # --------------------------------------------------------
    # USER OBJECT CLASS VALIDATION
    # --------------------------------------------------------

    def validate_object_class!(entry, position)
      classes = Array(entry[:objectclass])
        .map { |value| value.to_s.downcase }

      unless classes.include?("user") &&
             classes.include?("person") &&
             !classes.include?("computer")

        raise ResultIntegrityError,
              "Unexpected directory object at position #{position}"
      end
    end

    # --------------------------------------------------------
    # DUPLICATE IDENTITY PROTECTION
    # --------------------------------------------------------

    def register_unique!(collection, value, label, position)
      unless collection.add?(value)
        raise ResultIntegrityError,
              "Duplicate #{label} at position #{position}"
      end
    end
  end
end
