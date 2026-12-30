# frozen_string_literal: true

require "net/ldap"
require "time"
require "date"

module ActiveDirectory
  class GroupAttributeNormalisation
    class NormalisationError < StandardError; end

    NORMALISED_ATTRIBUTES = %i[
      ad_object_guid
      object_sid
      sam_account_name
      distinguished_name
      common_name
      display_name
      group_type
      admin_count
      is_critical_system_object
      managed_by_distinguished_name
      description
      email
      ad_created_at
      ad_changed_at
    ].freeze

    SIGNED_INT32_MIN = -2_147_483_648
    SIGNED_INT32_MAX = 2_147_483_647
    UNSIGNED_INT32_MAX = 4_294_967_295

    attr_reader :entry

    # --------------------------------------------------------
    # INITIALISATION
    # --------------------------------------------------------

    def initialize(entry:)
      unless entry.is_a?(Net::LDAP::Entry)
        raise NormalisationError,
              "A valid LDAP group entry is required"
      end

      @entry = entry
    end

    # --------------------------------------------------------
    # NORMALISED ATTRIBUTE CONTRACT
    # --------------------------------------------------------

    def call
      validate_object_class!

      attributes = {
        ad_object_guid: normalise_guid,
        object_sid: normalise_sid,

        sam_account_name: text_value(
          :samaccountname,
          required: true,
          maximum: 256
        ),

        distinguished_name: normalise_distinguished_name,

        common_name: text_value(
          :cn,
          maximum: 255
        ),

        display_name: text_value(
          :displayname,
          maximum: 255
        ),

        group_type: integer_value(
          :grouptype,
          required: true,
          minimum: SIGNED_INT32_MIN,
          maximum: UNSIGNED_INT32_MAX
        ),

        admin_count: integer_value(
          :admincount,
          minimum: 0,
          maximum: SIGNED_INT32_MAX
        ),

        is_critical_system_object: boolean_value(
          :iscriticalsystemobject
        ),

        managed_by_distinguished_name: text_value(
          :managedby
        ),

        description: text_value(
          :description,
          multiline: true
        ),

        email: text_value(
          :mail,
          maximum: 1024
        ),

        ad_created_at: datetime_value(
          :whencreated
        ),

        ad_changed_at: datetime_value(
          :whenchanged
        )
      }

      attributes.each_value do |value|
        value.freeze unless value.nil?
      end

      attributes.freeze
    end

    private

    # --------------------------------------------------------
    # LDAP OBJECT CLASS VALIDATION
    # --------------------------------------------------------

    def validate_object_class!
      values = Array(entry[:objectclass])

      classes = values.map do |value|
        unless value.is_a?(String)
          raise NormalisationError,
                "Invalid LDAP object class"
        end

        text = value.dup.force_encoding(
          Encoding::UTF_8
        )

        unless text.valid_encoding?
          raise NormalisationError,
                "Invalid LDAP object class encoding"
        end

        text.downcase
      end

      unless classes.include?("group") &&
             (classes & %w[user person computer]).empty?
        raise NormalisationError,
              "LDAP entry is not a group"
      end
    end

    # --------------------------------------------------------
    # SINGLE VALUE EXTRACTION
    # --------------------------------------------------------

    def single_value(attribute, required: false)
      values = Array(entry[attribute])

      if values.empty?
        if required
          raise NormalisationError,
                "Missing required LDAP attribute: #{attribute}"
        end

        return nil
      end

      unless values.length == 1 &&
             values.first.is_a?(String)
        raise NormalisationError,
              "Invalid LDAP attribute cardinality: #{attribute}"
      end

      values.first
    end

    # --------------------------------------------------------
    # UTF-8 TEXT NORMALISATION
    # --------------------------------------------------------

    def text_value(
      attribute,
      required: false,
      maximum: nil,
      multiline: false
    )
      raw = single_value(
        attribute,
        required: required
      )

      return nil if raw.nil?

      value = raw.dup.force_encoding(
        Encoding::UTF_8
      )

      unless value.valid_encoding?
        raise NormalisationError,
              "Invalid UTF-8 attribute: #{attribute}"
      end

      prohibited = if multiline
        /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/
      else
        /[\x00-\x1f\x7f]/
      end

      if value.match?(prohibited)
        raise NormalisationError,
              "Invalid control character: #{attribute}"
      end

      if value.strip.empty?
        if required
          raise NormalisationError,
                "Blank required LDAP attribute: #{attribute}"
        end

        return nil
      end

      if maximum && value.length > maximum
        raise NormalisationError,
              "LDAP attribute exceeds maximum length: #{attribute}"
      end

      value
    end

    # --------------------------------------------------------
    # ACTIVE DIRECTORY GUID NORMALISATION
    # --------------------------------------------------------

    def normalise_guid
      raw = single_value(
        :objectguid,
        required: true
      )

      unless raw.bytesize == 16 &&
             raw.bytes.any? { |byte| byte != 0 }
        raise NormalisationError,
              "Invalid binary object GUID"
      end

      first, second, third = raw.unpack("Vvv")

      fourth = raw.byteslice(8, 2).unpack1("H*")
      fifth = raw.byteslice(10, 6).unpack1("H*")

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
    # ACTIVE DIRECTORY SID NORMALISATION
    # --------------------------------------------------------

    def normalise_sid
      raw = single_value(
        :objectsid,
        required: true
      )

      revision = raw.getbyte(0)
      count = raw.getbyte(1)

      unless revision == 1 &&
             count &&
             count.between?(1, 15) &&
             raw.bytesize == 8 + (4 * count)
        raise NormalisationError,
              "Invalid binary object SID"
      end

      authority = raw.byteslice(2, 6).bytes.reduce(0) do |value, byte|
        (value << 8) | byte
      end

      subauthorities = raw.byteslice(
        8,
        count * 4
      ).unpack("V*")

      [
        "S",
        revision,
        authority,
        *subauthorities
      ].join("-")
    end

    # --------------------------------------------------------
    # DISTINGUISHED NAME INTEGRITY
    # --------------------------------------------------------

    def normalise_distinguished_name
      value = text_value(
        :distinguishedname,
        required: true
      )

      actual = entry.dn.to_s.dup.force_encoding(
        Encoding::UTF_8
      )

      unless actual.valid_encoding? &&
             actual.casecmp?(value)
        raise NormalisationError,
              "LDAP distinguished name mismatch"
      end

      value
    end

    # --------------------------------------------------------
    # INTEGER NORMALISATION
    # --------------------------------------------------------

    def integer_value(
      attribute,
      required: false,
      minimum:,
      maximum:
    )
      raw = single_value(
        attribute,
        required: required
      )

      return nil if raw.nil?

      unless raw.ascii_only? &&
             raw.match?(/\A-?[0-9]{1,10}\z/)
        raise NormalisationError,
              "Invalid integer attribute: #{attribute}"
      end

      value = Integer(raw, 10)

      unless value.between?(minimum, maximum)
        raise NormalisationError,
              "Integer attribute outside supported range: #{attribute}"
      end

      value
    end

    # --------------------------------------------------------
    # BOOLEAN NORMALISATION
    # --------------------------------------------------------

    def boolean_value(attribute)
      raw = single_value(attribute)

      return nil if raw.nil?

      unless raw.ascii_only?
        raise NormalisationError,
              "Invalid boolean attribute: #{attribute}"
      end

      case raw.upcase
      when "TRUE"
        true
      when "FALSE"
        false
      else
        raise NormalisationError,
              "Invalid boolean attribute: #{attribute}"
      end
    end

    # --------------------------------------------------------
    # ACTIVE DIRECTORY GENERALISED TIME
    # --------------------------------------------------------

    def datetime_value(attribute)
      raw = single_value(attribute)

      return nil if raw.nil?

      unless raw.ascii_only?
        raise NormalisationError,
              "Invalid datetime encoding: #{attribute}"
      end

      match = /\A(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:\.(\d{1,9}))?Z\z/.match(raw)

      unless match
        raise NormalisationError,
              "Invalid generalised time: #{attribute}"
      end

      year, month, day, hour, minute, second =
        match.captures.first(6).map do |value|
          Integer(value, 10)
        end

      valid =
        year.between?(1, 9999) &&
        Date.valid_date?(
          year,
          month,
          day,
          Date::GREGORIAN
        ) &&
        hour.between?(0, 23) &&
        minute.between?(0, 59) &&
        second.between?(0, 59)

      unless valid
        raise NormalisationError,
              "Invalid calendar datetime: #{attribute}"
      end

      fraction = match[7]

      fractional_seconds = if fraction
        Rational(
          Integer(fraction, 10),
          10**fraction.length
        )
      else
        0
      end

      Time.utc(
        year,
        month,
        day,
        hour,
        minute,
        second + fractional_seconds
      )

    rescue ArgumentError, RangeError
      raise NormalisationError,
            "Invalid datetime attribute: #{attribute}"
    end
  end
end
