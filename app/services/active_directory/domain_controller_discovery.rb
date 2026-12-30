
# frozen_string_literal: true

require "net/ldap"

module ActiveDirectory
  class DomainControllerDiscovery
    SERVER_TRUST_ACCOUNT = 8192
    PARTIAL_SECRETS_ACCOUNT = 67_108_864

    ATTRIBUTES = %w[
      cn
      dNSHostName
      distinguishedName
      objectGUID
      operatingSystem
      operatingSystemVersion
      userAccountControl
      primaryGroupID
    ].freeze

    DNS_NAME_PATTERN =
      DomainConnection::DNS_NAME_PATTERN

    class DiscoveryError < StandardError; end
    class InvalidRecordError < DiscoveryError; end
    class ConfigurationError < DiscoveryError; end

    Record = Struct.new(
      :hostname,
      :fqdn,
      :distinguished_name,
      :object_guid,
      :operating_system,
      :operating_system_version,
      :read_only,
      keyword_init: true
    )

    Result = Struct.new(
      :directory_domain_id,
      :domain_name,
      :records,
      :discovered_at,
      keyword_init: true
    ) do
      def count
        records.length
      end
    end

    attr_reader :domain

    def initialize(domain:, connection: nil)
      unless domain.is_a?(DirectoryDomain) &&
             domain.persisted?

        raise ConfigurationError,
              "A registered directory domain is required"
      end

      @domain = domain

      @connection =
        connection || DomainConnection.new(
          domain: domain
        )

      unless @connection.domain_name ==
             domain.dns_name.to_s.downcase

        raise ConfigurationError,
              "Connection domain does not match discovery domain"
      end
    end

    # --------------------------------------------------------
    # DOMAIN CONTROLLER DISCOVERY
    # --------------------------------------------------------

    def discover
      unless @connection.discovery_ready?
        raise ConfigurationError,
              "Directory discovery is not enabled"
      end

      entries = @connection.search(
        filter: discovery_filter,
        attributes: ATTRIBUTES,
        scope: Net::LDAP::SearchScope_WholeSubtree,
        size: 0
      )

      unless entries.is_a?(Array)
        raise DiscoveryError,
              "Invalid domain controller discovery response"
      end

      records = entries.map do |entry|
        build_record(entry)
      end

      validate_unique_records!(records)

      records = records.sort_by(&:fqdn).freeze

      Result.new(
        directory_domain_id: domain.id,
        domain_name: domain.dns_name.to_s.dup.freeze,
        records: records,
        discovered_at: Time.current
      ).freeze

    rescue DomainConnection::ConnectionError
      raise DiscoveryError,
            "Domain controller directory query failed"
    end

    private

    # --------------------------------------------------------
    # LDAP DISCOVERY FILTER
    # --------------------------------------------------------

    def discovery_filter
      computer_filter =
        Net::LDAP::Filter.eq(
          "objectCategory",
          "computer"
        )

      writable_dc_filter =
        Net::LDAP::Filter.construct(
          "(userAccountControl:1.2.840.113556.1.4.803:=8192)"
        )

      read_only_dc_filter =
        Net::LDAP::Filter.construct(
          "(userAccountControl:1.2.840.113556.1.4.803:=67108864)"
        )

      writable_group_filter =
        Net::LDAP::Filter.eq(
          "primaryGroupID",
          "516"
        )

      read_only_group_filter =
        Net::LDAP::Filter.eq(
          "primaryGroupID",
          "521"
        )

      computer_filter & (
        writable_dc_filter |
        read_only_dc_filter |
        writable_group_filter |
        read_only_group_filter
      )
    end

    # --------------------------------------------------------
    # NORMALISE LDAP RECORD
    # --------------------------------------------------------

    def build_record(entry)
      fqdn = attribute(
        entry,
        :dnshostname
      ).to_s.strip.downcase.sub(/\.\z/, "")

      unless DNS_NAME_PATTERN.match?(fqdn)
        raise InvalidRecordError,
              "Domain controller has an invalid DNS hostname"
      end

      unless fqdn.end_with?(
        ".#{domain.dns_name.downcase}"
      )
        raise InvalidRecordError,
              "Domain controller hostname is outside the registered domain"
      end

      hostname = fqdn.split(".").first

      dn = attribute(
        entry,
        :distinguishedname
      ).to_s.strip

      if dn.empty?
        raise InvalidRecordError,
              "Domain controller distinguished name is missing"
      end

      guid = normalise_guid(
        attribute(entry, :objectguid)
      )

      uac = integer_attribute(
        entry,
        :useraccountcontrol
      )

      primary_group = integer_attribute(
        entry,
        :primarygroupid
      )

      writable =
        (uac && (uac & SERVER_TRUST_ACCOUNT) != 0) ||
        primary_group == 516

      read_only =
        (uac && (uac & PARTIAL_SECRETS_ACCOUNT) != 0) ||
        primary_group == 521

      unless writable || read_only
        raise InvalidRecordError,
              "Computer record is not classified as a domain controller"
      end

      Record.new(
        hostname: hostname.freeze,
        fqdn: fqdn.freeze,
        distinguished_name: dn.freeze,
        object_guid: guid.freeze,
        operating_system: optional_text(
          entry,
          :operatingsystem
        ),
        operating_system_version: optional_text(
          entry,
          :operatingsystemversion
        ),
        read_only: !!read_only
      ).freeze
    end

    # --------------------------------------------------------
    # SAFE LDAP ATTRIBUTE ACCESS
    # --------------------------------------------------------

    def attribute(entry, name)
      Array(entry[name]).first
    end

    def optional_text(entry, name)
      value = attribute(entry, name).to_s.strip

      value.empty? ? nil : value.freeze
    end

    def integer_attribute(entry, name)
      value = attribute(entry, name)

      return nil if value.nil?

      number = Integer(value.to_s, 10)

      unless number.between?(0, 4_294_967_295)
        raise InvalidRecordError,
              "Directory numeric attribute is outside its valid range"
      end

      number

    rescue ArgumentError, TypeError
      raise InvalidRecordError,
            "Directory numeric attribute is invalid"
    end

    # --------------------------------------------------------
    # ACTIVE DIRECTORY GUID CONVERSION
    # --------------------------------------------------------

    def normalise_guid(value)
      unless value.is_a?(String) &&
             value.bytesize == 16

        raise InvalidRecordError,
              "Domain controller object GUID is invalid"
      end

      bytes = value.b

      first = bytes.byteslice(0, 4)
        .unpack1("V")

      second = bytes.byteslice(4, 2)
        .unpack1("v")

      third = bytes.byteslice(6, 2)
        .unpack1("v")

      fourth = bytes.byteslice(8, 2)
        .unpack1("H*")

      fifth = bytes.byteslice(10, 6)
        .unpack1("H*")

      format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        fourth,
        fifth
      )
    end

    # --------------------------------------------------------
    # DUPLICATE IDENTITY PROTECTION
    # --------------------------------------------------------

    def validate_unique_records!(records)
      guids = records.map(&:object_guid)
      fqdns = records.map(&:fqdn)

      unless guids.uniq.length == guids.length
        raise InvalidRecordError,
              "Duplicate domain controller object GUID detected"
      end

      unless fqdns.uniq.length == fqdns.length
        raise InvalidRecordError,
              "Duplicate domain controller DNS hostname detected"
      end

      true
    end
  end
end
