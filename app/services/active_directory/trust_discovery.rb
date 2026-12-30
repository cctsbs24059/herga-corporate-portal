# frozen_string_literal: true

require "net/ldap"

module ActiveDirectory
  class TrustDiscovery
    ATTRIBUTES = %w[
      trustPartner
      flatName
      trustDirection
      trustType
      trustAttributes
      distinguishedName
      objectGUID
      securityIdentifier
    ].freeze

    UINT32_MAX = 4_294_967_295

    TARGET_NAME_PATTERN =
      /\A(?=.{1,253}\z)[a-z0-9_](?:[a-z0-9_.-]*[a-z0-9_])?\z/i

    class DiscoveryError < StandardError; end
    class ConfigurationError < DiscoveryError; end
    class InvalidRecordError < DiscoveryError; end

    Record = Struct.new(
      :target_dns_name,
      :target_netbios_name,
      :trust_direction,
      :trust_type,
      :trust_attributes,
      :distinguished_name,
      :object_guid,
      :security_identifier,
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
        connection || DomainConnection.new(domain: domain)

      unless @connection.domain_name ==
             domain.dns_name.to_s.downcase
        raise ConfigurationError,
              "Connection domain does not match discovery domain"
      end
    end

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
              "Invalid trust discovery response"
      end

      records = entries.map do |entry|
        build_record(entry)
      end

      validate_unique_records!(records)

      Result.new(
        directory_domain_id: domain.id,
        domain_name: domain.dns_name.to_s.dup.freeze,
        records: records.sort_by(&:target_dns_name).freeze,
        discovered_at: Time.current
      ).freeze

    rescue DomainConnection::ConnectionError
      raise DiscoveryError,
            "Trusted-domain directory query failed",
            cause: nil
    end

    private

    def discovery_filter
      Net::LDAP::Filter.eq(
        "objectClass",
        "trustedDomain"
      )
    end

    def build_record(entry)
      target = required_text(entry, :trustpartner)
        .downcase

      unless TARGET_NAME_PATTERN.match?(target) &&
             target.split(".", -1).all? do |label|
               label.length.between?(1, 63) &&
                 !label.start_with?("-") &&
                 !label.end_with?("-")
             end
        raise InvalidRecordError,
              "Invalid trusted-domain target name"
      end

      if target == domain.dns_name.to_s.downcase
        raise InvalidRecordError,
              "Self-referencing directory trust"
      end

      Record.new(
        target_dns_name: target.freeze,

        target_netbios_name:
          optional_text(entry, :flatname),

        trust_direction:
          unsigned_integer(entry, :trustdirection),

        trust_type:
          unsigned_integer(entry, :trusttype),

        trust_attributes:
          unsigned_integer(entry, :trustattributes),

        distinguished_name:
          required_text(entry, :distinguishedname),

        object_guid:
          decode_guid(attribute(entry, :objectguid)),

        security_identifier:
          decode_sid(attribute(entry, :securityidentifier))
      ).freeze
    end

    def attribute(entry, name)
      values = entry[name]

      return nil if values.nil? || values.empty?

      unless values.is_a?(Array) && values.length == 1
        raise InvalidRecordError,
              "Unexpected LDAP attribute cardinality"
      end

      values.first
    end

    def optional_text(entry, name)
      value = attribute(entry, name)

      return nil if value.nil?

      unless value.is_a?(String)
        raise InvalidRecordError,
              "Invalid LDAP text attribute"
      end

      text = value.dup.force_encoding(Encoding::UTF_8)

      unless text.valid_encoding? &&
             !text.match?(/[[:cntrl:]]/)
        raise InvalidRecordError,
              "Invalid LDAP text encoding"
      end

      text = text.strip

      return nil if text.empty?

      text.freeze
    end

    def required_text(entry, name)
      value = optional_text(entry, name)

      if value.nil?
        raise InvalidRecordError,
              "Required LDAP attribute is missing"
      end

      value
    end

    def unsigned_integer(entry, name)
      value = attribute(entry, name)

      unless value.is_a?(String) &&
             value.match?(/\A[0-9]{1,10}\z/)
        raise InvalidRecordError,
              "Invalid numeric trust attribute"
      end

      number = Integer(value, 10)

      unless number.between?(0, UINT32_MAX)
        raise InvalidRecordError,
              "Trust attribute exceeds unsigned 32-bit range"
      end

      number
    end

    def decode_guid(value)
      unless value.is_a?(String) &&
             value.bytesize == 16
        raise InvalidRecordError,
              "Invalid trusted-domain object GUID"
      end

      first, second, third, remainder =
        value.b.unpack("VvvH16")

      format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        remainder[0, 4],
        remainder[4, 12]
      ).freeze
    end

    def decode_sid(value)
      return nil if value.nil?

      unless value.is_a?(String) &&
             value.bytesize >= 8
        raise InvalidRecordError,
              "Invalid trusted-domain SID"
      end

      bytes = value.b
      revision = bytes.getbyte(0)
      count = bytes.getbyte(1)

      unless revision == 1 &&
             count.between?(1, 15) &&
             bytes.bytesize == 8 + count * 4
        raise InvalidRecordError,
              "Invalid trusted-domain SID structure"
      end

      authority = bytes.byteslice(2, 6)
        .bytes.reduce(0) do |number, byte|
          (number << 8) | byte
        end

      subauthorities =
        bytes.byteslice(8, count * 4).unpack("V*")

      (
        [ "S", revision, authority ] + subauthorities
      ).join("-").freeze
    end

    def validate_unique_records!(records)
      targets = records.map(&:target_dns_name)
      guids = records.map(&:object_guid)

      unless targets.uniq.length == targets.length
        raise InvalidRecordError,
              "Duplicate trusted-domain target"
      end

      unless guids.uniq.length == guids.length
        raise InvalidRecordError,
              "Duplicate trusted-domain object GUID"
      end
    end
  end
end
