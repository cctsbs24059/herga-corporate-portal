# frozen_string_literal: true

require "time"

module ActiveDirectory
  class ComputerAttributeNormalisation
    WINDOWS_EPOCH_OFFSET = 116_444_736_000_000_000
    WINDOWS_TICKS_PER_SECOND = 10_000_000

    DNS_NAME_PATTERN =
      /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

    class NormalisationError < StandardError; end

    def initialize(entry:)
      @entry = entry
    end

    def call
      flags = unsigned_integer(
        scalar(:useraccountcontrol, required: true),
        maximum: 4_294_967_295
      )

      operating_system = text(:operatingsystem)

      @warnings = []
      @observed_dns_hostname = nil
      normalized_fqdn = dns_hostname

      classification = ComputerClassification.new(
        operating_system: operating_system,
        user_account_control: flags
      ).call

      {
        ad_object_guid: object_guid,
        ad_object_sid: object_sid,
        hostname: text(:cn, required: true),
        fqdn: normalized_fqdn,
        observed_dns_hostname: @observed_dns_hostname,
        normalisation_warnings: @warnings.freeze,
        ad_computer_account_name:
          text(:samaccountname, required: true),
        distinguished_name:
          text(:distinguishedname, required: true, maximum: 8192),
        operating_system: operating_system,
        ad_operating_system_version:
          text(:operatingsystemversion),
        ad_operating_system_service_pack:
          text(:operatingsystemservicepack),
        ad_user_account_control: flags,
        ad_enabled: classification.fetch(:ad_enabled),
        asset_type: classification.fetch(:asset_type),
        domain_controller: classification.fetch(:domain_controller),
        workstation_trust_account:
          classification.fetch(:workstation_trust_account),
        description: text(:description, maximum: 8192),
        ad_last_logon_at: windows_filetime(:lastlogontimestamp),
        password_last_set_at: windows_filetime(:pwdlastset),
        ad_created_at: generalized_time(:whencreated),
        ad_changed_at: generalized_time(:whenchanged)
      }.freeze
    end

    private

    def scalar(attribute, required: false)
      values = Array(@entry[attribute])

      if values.empty?
        if required
          raise NormalisationError,
                "Missing required computer attribute: #{attribute}"
        end

        return nil
      end

      unless values.length == 1 && values.first.is_a?(String)
        raise NormalisationError,
              "Invalid scalar computer attribute: #{attribute}"
      end

      values.first
    end

    def text(attribute, required: false, maximum: 255)
      raw = scalar(attribute, required: required)

      return nil if raw.nil?

      value = raw.dup.force_encoding(Encoding::UTF_8)

      unless value.valid_encoding? &&
             !value.include?("\0") &&
             value.length <= maximum
        raise NormalisationError,
              "Invalid text computer attribute: #{attribute}"
      end

      value = value.strip

      if required && value.empty?
        raise NormalisationError,
              "Empty required computer attribute: #{attribute}"
      end

      value.empty? ? nil : value
    end

    def object_guid
      raw = scalar(:objectguid, required: true)

      unless raw.bytesize == 16
        raise NormalisationError, "Invalid binary computer GUID"
      end

      first, second, third = raw.unpack("Vvv")

      tail = raw.byteslice(8, 8).unpack1("H*")

      guid = format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        tail[0, 4],
        tail[4, 12]
      )

      if guid == "00000000-0000-0000-0000-000000000000"
        raise NormalisationError, "Null computer GUID"
      end

      guid
    end

    def object_sid
      raw = scalar(:objectsid, required: true)

      unless raw.bytesize >= 8
        raise NormalisationError, "Invalid binary computer SID"
      end

      revision = raw.getbyte(0)
      count = raw.getbyte(1)

      unless revision == 1 &&
             count.between?(1, 15) &&
             raw.bytesize == 8 + count * 4
        raise NormalisationError, "Invalid computer SID structure"
      end

      authority = raw.byteslice(2, 6).bytes.reduce(0) do |value, byte|
        (value << 8) | byte
      end

      subauthorities = raw.byteslice(8, count * 4).unpack("V*")

      sid = [ "S", revision, authority, *subauthorities ].join("-")

      unless sid.match?(/\AS-1-5-21-\d+-\d+-\d+-\d+\z/)
        raise NormalisationError, "Invalid domain computer SID"
      end

      sid
    end

    def dns_hostname
      values = Array(@entry[:dnshostname])

      return nil if values.empty?

      unless values.length == 1 && values.first.is_a?(String)
        @warnings << "Invalid DNS hostname attribute cardinality"
        return nil
      end

      raw = values.first.dup.force_encoding(Encoding::UTF_8)

      unless raw.valid_encoding? &&
             !raw.match?(/[[:cntrl:]]/) &&
             raw.bytesize <= 1024

        @warnings << "Invalid DNS hostname attribute encoding or length"
        return nil
      end

      value = raw.strip

      return nil if value.empty?

      @observed_dns_hostname = value.freeze

      candidate = value.downcase.delete_suffix(".")

      unless DNS_NAME_PATTERN.match?(candidate)
        @warnings << "Invalid DNS hostname excluded from FQDN"
        return nil
      end

      candidate
    end

    def unsigned_integer(value, maximum:)
      unless value.is_a?(String) &&
             value.ascii_only? &&
             value.match?(/\A[0-9]{1,20}\z/)
        raise NormalisationError, "Invalid unsigned directory integer"
      end

      number = Integer(value, 10)

      unless number.between?(0, maximum)
        raise NormalisationError, "Directory integer out of range"
      end

      number
    end

    def windows_filetime(attribute)
      raw = scalar(attribute)

      return nil if raw.nil? || raw.empty?

      ticks = unsigned_integer(
        raw,
        maximum: 9_223_372_036_854_775_807
      )

      return nil if ticks.zero?
      return nil if ticks <= WINDOWS_EPOCH_OFFSET

      seconds = Rational(
        ticks - WINDOWS_EPOCH_OFFSET,
        WINDOWS_TICKS_PER_SECOND
      )

      result = Time.at(seconds).utc

      if result.year > 9999
        raise NormalisationError, "Directory timestamp out of range"
      end

      result
    rescue RangeError, ArgumentError
      raise NormalisationError,
            "Invalid computer timestamp: #{attribute}"
    end

    def generalized_time(attribute)
      value = text(attribute, maximum: 40)

      return nil if value.nil?

      unless value.match?(/\A\d{14}(?:\.\d{1,7})?Z\z/)
        raise NormalisationError,
              "Invalid generalized time: #{attribute}"
      end

      format = value.include?(".") ?
        "%Y%m%d%H%M%S.%NZ" :
        "%Y%m%d%H%M%SZ"

      Time.strptime(value, format).utc
    rescue ArgumentError
      raise NormalisationError,
            "Invalid computer timestamp: #{attribute}"
    end
  end
end
