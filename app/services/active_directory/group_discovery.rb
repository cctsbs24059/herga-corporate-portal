# frozen_string_literal: true

require "net/ldap"
require "set"

module ActiveDirectory
  class GroupDiscovery
    class DiscoveryError < StandardError; end
    class ConfigurationError < DiscoveryError; end
    class ResultIntegrityError < DiscoveryError; end

    REQUIRED_ATTRIBUTES = %w[
      objectGUID
      objectSid
      sAMAccountName
      distinguishedName
      objectClass
      groupType
    ].freeze

    ATTRIBUTES = %w[
      objectGUID
      objectSid
      sAMAccountName
      distinguishedName
      objectClass
      objectCategory
      cn
      name
      displayName
      groupType
      adminCount
      isCriticalSystemObject
      managedBy
      description
      mail
      whenCreated
      whenChanged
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

      def population_completeness_verified?
        false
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
    # READ-ONLY GROUP DISCOVERY
    # --------------------------------------------------------

    def call
      started_at = Process.clock_gettime(
        Process::CLOCK_MONOTONIC
      )

      validate_discovery_eligibility!

      entries = @connection.search(
        filter: group_filter,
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
        entries: entries.dup.freeze,
        discovered_at: Time.current,
        duration_seconds: elapsed.round(3)
      ).freeze
    end

    private

    # --------------------------------------------------------
    # DISCOVERY ELIGIBILITY
    # --------------------------------------------------------

    def validate_discovery_eligibility!
      domain.reload

      unless domain.discovery_ready?
        raise ConfigurationError,
              "Directory group discovery is not enabled"
      end

      unless @connection.domain_name.to_s.casecmp?(
        domain.dns_name.to_s
      )
        raise ConfigurationError,
              "Directory connection domain mismatch"
      end
    end

    # --------------------------------------------------------
    # LDAP GROUP FILTER
    # --------------------------------------------------------

    def group_filter
      Net::LDAP::Filter.eq("objectClass", "group")
    end

    # --------------------------------------------------------
    # RESULT INTEGRITY
    # --------------------------------------------------------

    def validate_result!(entries)
      unless entries.is_a?(Array)
        raise ResultIntegrityError,
              "Invalid LDAP group result collection"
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
          entry, :objectguid, position, binary: true
        )

        sid = required_value!(
          entry, :objectsid, position, binary: true
        )

        account = required_value!(
          entry, :samaccountname, position
        )

        dn = required_value!(
          entry, :distinguishedname, position
        )

        group_type = required_value!(
          entry, :grouptype, position
        )

        validate_guid!(guid, position)
        validate_sid!(sid, position)
        validate_account!(account, position)
        validate_dn!(dn, position)
        validate_entry_dn!(entry, dn, position)
        validate_object_class!(entry, position)
        validate_group_type!(group_type, position)

        register_unique!(
          seen_guids, guid.b, "GUID", position
        )

        register_unique!(
          seen_sids, sid.b, "SID", position
        )

        register_unique!(
          seen_dns, dn.downcase, "distinguished name", position
        )

        register_unique!(
          seen_accounts, account.downcase, "account name", position
        )
      end

      true
    end

    # --------------------------------------------------------
    # REQUIRED ATTRIBUTES
    # --------------------------------------------------------

    def required_value!(entry, attribute, position, binary: false)
      values = Array(entry[attribute])

      unless values.length == 1 &&
             values.first.is_a?(String) &&
             !values.first.empty?
        raise ResultIntegrityError,
              "Missing or invalid #{attribute} at position #{position}"
      end

      value = values.first

      return value if binary

      text = value.dup.force_encoding(Encoding::UTF_8)

      unless text.valid_encoding? &&
             !text.strip.empty? &&
             !text.match?(/[\x00-\x1f\x7f]/)
        raise ResultIntegrityError,
              "Invalid #{attribute} at position #{position}"
      end

      text
    end

    # --------------------------------------------------------
    # GUID AND SID VALIDATION
    # --------------------------------------------------------

    def validate_guid!(guid, position)
      unless guid.bytesize == 16 &&
             guid.bytes.any? { |byte| byte != 0 }
        raise ResultIntegrityError,
              "Invalid object GUID at position #{position}"
      end
    end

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
    # ACCOUNT NAME VALIDATION
    # --------------------------------------------------------

    def validate_account!(account, position)
      if account.length > 256
        raise ResultIntegrityError,
              "Invalid group account name at position #{position}"
      end
    end

    # --------------------------------------------------------
    # DOMAIN NAMING CONTEXT BOUNDARY
    # --------------------------------------------------------

    def validate_dn!(dn, position)
      expected = domain.dns_name
        .to_s
        .split(".")
        .map { |label| "DC=#{label}" }

      components = split_dn(dn)

      valid =
        components &&
        components.length > expected.length &&
        components.last(expected.length).zip(expected).all? do |actual, target|
          actual.casecmp?(target)
        end

      if valid
        relative = components.first(
          components.length - expected.length
        )

        valid = relative.all? do |component|
          valid_relative_rdn?(component)
        end

        valid &&= !relative.last.casecmp?("CN=Configuration")
      end

      unless valid
        raise ResultIntegrityError,
              "Group naming context mismatch at position #{position}"
      end
    end

    def split_dn(value)
      components = []
      current = +""
      escaped = false

      value.each_char do |character|
        if escaped
          current << character
          escaped = false
        elsif character == "\\"
          current << character
          escaped = true
        elsif character == ","
          return nil if current.empty?

          components << current
          current = +""
        else
          current << character
        end
      end

      return nil if escaped || current.empty?

      components << current
      components
    end

    def valid_relative_rdn?(component)
      match = /\A(?:CN|OU)=(.+)\z/i.match(component)

      return false unless match

      value = match[1]

      return false if value.start_with?(" ", "#")

      # Determine whether a final space is escaped.
      if value.end_with?(" ")
        preceding = value[0...-1]
        trailing_slashes = preceding[/\\+\z/].to_s.length

        return false if trailing_slashes.even?
      end

      value.match?(
        /\A(?:\\[ ,+"\\<>;=#]|[^\\,+"<>;=\x00-\x1f\x7f])+\z/
      )
    end

    def validate_entry_dn!(entry, dn, position)
      actual = entry.dn.to_s.dup.force_encoding(
        Encoding::UTF_8
      )

      unless actual.valid_encoding? &&
             actual.casecmp?(dn)
        raise ResultIntegrityError,
              "LDAP entry DN mismatch at position #{position}"
      end
    end

    # --------------------------------------------------------
    # GROUP OBJECT CLASS
    # --------------------------------------------------------

    def validate_object_class!(entry, position)
      values = Array(entry[:objectclass])

      unless values.all? { |value| value.is_a?(String) }
        raise ResultIntegrityError,
              "Invalid object class at position #{position}"
      end

      classes = values.map do |value|
        value.dup.force_encoding(Encoding::UTF_8)
      end

      unless classes.all?(&:valid_encoding?)
        raise ResultIntegrityError,
              "Invalid object class encoding at position #{position}"
      end

      classes = classes.map(&:downcase)

      unless classes.include?("group") &&
             (classes & %w[user person computer]).empty?
        raise ResultIntegrityError,
              "Unexpected directory object at position #{position}"
      end
    end

    # --------------------------------------------------------
    # RAW GROUP TYPE VALIDATION
    # --------------------------------------------------------

    def validate_group_type!(value, position)
      valid = value.match?(/\A-?[0-9]{1,10}\z/)

      if valid
        number = Integer(value, 10)

        valid = number.between?(
          -2_147_483_648,
          4_294_967_295
        )
      end

      unless valid
        raise ResultIntegrityError,
              "Invalid groupType at position #{position}"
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
