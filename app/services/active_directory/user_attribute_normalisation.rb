# frozen_string_literal: true

require "net/ldap"
require "time"

module ActiveDirectory
  class UserAttributeNormalisation
    class NormalisationError < StandardError; end

    FILETIME_TICKS_PER_SECOND = 10_000_000

    FILETIME_UNIX_EPOCH = 116_444_736_000_000_000

    MAX_SIGNED_INTEGER = 9_223_372_036_854_775_807

    MAX_UNSIGNED_32_BIT = 4_294_967_295

    MAX_TIMESTAMP = Time.utc(
      9999, 12, 31, 23, 59, 59
    ).freeze

    REQUIRED_TEXT_ATTRIBUTES = {
      sam_account_name: [ :samaccountname, 256 ],
      distinguished_name: [ :distinguishedname, nil ]
    }.freeze

    OPTIONAL_TEXT_ATTRIBUTES = {
      user_principal_name: [ :userprincipalname, 1024 ],
      given_name: [ :givenname, 255 ],
      surname: [ :sn, 255 ],
      display_name: [ :displayname, 255 ],
      initials: [ :initials, 64 ],
      department: [ :department, 255 ],
      company: [ :company, 255 ],
      job_title: [ :title, 255 ],
      employee_id: [ :employeeid, 255 ],
      employee_number: [ :employeenumber, 255 ],
      manager_distinguished_name: [ :manager, nil ],
      email: [ :mail, 1024 ],
      telephone_number: [ :telephonenumber, 255 ],
      mobile_number: [ :mobile, 255 ],
      office: [ :physicaldeliveryofficename, 255 ],
      description: [ :description, nil ]
    }.freeze

    INTEGER_ATTRIBUTES = {
      user_account_control: :useraccountcontrol,
      computed_user_account_control:
        :"msds-user-account-control-computed"
    }.freeze

    FILETIME_ATTRIBUTES = {
      account_expires_at: :accountexpires,
      password_last_set_at: :pwdlastset,
      password_expires_at:
        :"msds-userpasswordexpirytimecomputed",
      last_logon_timestamp: :lastlogontimestamp,
      lockout_at: :lockouttime
    }.freeze

    GENERALISED_TIME_ATTRIBUTES = {
      ad_created_at: :whencreated,
      ad_changed_at: :whenchanged
    }.freeze

    # --------------------------------------------------------
    # PUBLIC NORMALISATION INTERFACE
    # --------------------------------------------------------

    def initialize(entry:)
      unless entry.is_a?(Net::LDAP::Entry)
        raise NormalisationError,
              "A valid LDAP entry is required"
      end

      @entry = entry
    end

    def call
      attributes = {
        ad_object_guid: normalise_guid,
        object_sid: normalise_sid
      }

      REQUIRED_TEXT_ATTRIBUTES.each do |target, configuration|
        source, maximum = configuration

        attributes[target] = text_value(
          source,
          maximum: maximum,
          required: true
        )
      end

      OPTIONAL_TEXT_ATTRIBUTES.each do |target, configuration|
        source, maximum = configuration

        attributes[target] = text_value(
          source,
          maximum: maximum
        )
      end

      INTEGER_ATTRIBUTES.each do |target, source|
        attributes[target] = integer_value(
          source,
          maximum: MAX_UNSIGNED_32_BIT
        )
      end

      FILETIME_ATTRIBUTES.each do |target, source|
        attributes[target] = filetime_value(source)
      end

      GENERALISED_TIME_ATTRIBUTES.each do |target, source|
        attributes[target] = generalised_time_value(source)
      end

      attributes.freeze
    end

    private

    # --------------------------------------------------------
    # SINGLE-VALUED LDAP ATTRIBUTE EXTRACTION
    # --------------------------------------------------------

    def single_value(attribute, required: false)
      values = Array(@entry[attribute])

      if values.empty?
        if required
          raise NormalisationError,
                "Missing required attribute: #{attribute}"
        end

        return nil
      end

      unless values.length == 1 &&
             values.first.is_a?(String)

        raise NormalisationError,
              "Invalid attribute cardinality: #{attribute}"
      end

      values.first
    end

    # --------------------------------------------------------
    # UTF-8 TEXT NORMALISATION
    # --------------------------------------------------------

    def text_value(attribute, maximum: nil, required: false)
      raw = single_value(
        attribute,
        required: required
      )

      return nil if raw.nil?

      value = raw.dup.force_encoding(Encoding::UTF_8)

      unless value.valid_encoding? &&
             !value.include?("\x00")

        raise NormalisationError,
              "Invalid text encoding: #{attribute}"
      end

      # Preserve distinguished names rather than rewriting
      # their internal spacing or escaped characters.
      if [ :distinguishedname, :manager ].include?(attribute)
        value = value.strip
      else
        value = value.strip
      end

      if value.empty?
        if required
          raise NormalisationError,
                "Blank required attribute: #{attribute}"
        end

        return nil
      end

      if maximum && value.length > maximum
        raise NormalisationError,
              "Attribute exceeds field length: #{attribute}"
      end

      value.freeze
    end

    # --------------------------------------------------------
    # MICROSOFT BINARY GUID CONVERSION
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

      first, second, third, fourth, fifth =
        raw.unpack("VvvH4H12")

      format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        fourth,
        fifth
      ).freeze
    end

    # --------------------------------------------------------
    # BINARY SECURITY IDENTIFIER CONVERSION
    # --------------------------------------------------------

    def normalise_sid
      raw = single_value(
        :objectsid,
        required: true
      )

      revision = raw.getbyte(0)
      count = raw.getbyte(1)

      valid =
        revision == 1 &&
        count &&
        count.between?(1, 15) &&
        raw.bytesize == 8 + (4 * count)

      unless valid
        raise NormalisationError,
              "Invalid binary object SID"
      end

      authority = raw.byteslice(2, 6)
        .bytes
        .reduce(0) do |result, byte|
          (result << 8) | byte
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
      ].join("-").freeze
    end

    # --------------------------------------------------------
    # STRICT INTEGER CONVERSION
    # --------------------------------------------------------

    def integer_value(attribute, maximum:)
      raw = single_value(attribute)

      return nil if raw.nil?

      unless raw.ascii_only? &&
             raw.match?(/\A[0-9]+\z/)

        raise NormalisationError,
              "Invalid integer attribute: #{attribute}"
      end

      value = Integer(raw, 10)

      if value > maximum
        raise NormalisationError,
              "Integer attribute exceeds range: #{attribute}"
      end

      value
    end

    # --------------------------------------------------------
    # ACTIVE DIRECTORY FILETIME CONVERSION
    # --------------------------------------------------------

    def filetime_value(attribute)
      value = integer_value(
        attribute,
        maximum: MAX_SIGNED_INTEGER
      )

      return nil if value.nil?
      return nil if value.zero?

      # AD uses this value for accounts or passwords
      # that do not expire.
      if value == MAX_SIGNED_INTEGER
        if [
          :accountexpires,
          :"msds-userpasswordexpirytimecomputed"
        ].include?(attribute)

          return nil
        end

        raise NormalisationError,
              "Unexpected FILETIME sentinel: #{attribute}"
      end

      ticks = value - FILETIME_UNIX_EPOCH

      timestamp = Time.at(
        Rational(
          ticks,
          FILETIME_TICKS_PER_SECOND
        )
      ).utc

      if timestamp > MAX_TIMESTAMP
        raise NormalisationError,
              "FILETIME exceeds supported range: #{attribute}"
      end

      timestamp.freeze

    rescue RangeError, ArgumentError
      raise NormalisationError,
            "Invalid FILETIME attribute: #{attribute}"
    end

    # --------------------------------------------------------
    # LDAP GENERALISED TIME CONVERSION
    # --------------------------------------------------------

    def generalised_time_value(attribute)
      raw = single_value(attribute)

      return nil if raw.nil?

      unless raw.ascii_only?
        raise NormalisationError,
              "Invalid Generalised Time: #{attribute}"
      end

      match = raw.match(
        /\A(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:[.,](\d{1,9}))?(Z|[+-]\d{4})\z/
      )

      unless match
        raise NormalisationError,
              "Invalid Generalised Time: #{attribute}"
      end

      year, month, day, hour, minute, second =
        match.captures.first(6).map(&:to_i)

      fraction = match[7]
      timezone = match[8]

      unless year.between?(1, 9999) &&
             month.between?(1, 12) &&
             day.between?(1, 31) &&
             hour.between?(0, 23) &&
             minute.between?(0, 59) &&
             second.between?(0, 59)

        raise NormalisationError,
              "Invalid Generalised Time components: #{attribute}"
      end

      unless Date.valid_date?(year, month, day)
        raise NormalisationError,
              "Invalid calendar date: #{attribute}"
      end

      fractional_second =
        if fraction
          Rational(
            fraction.to_i,
            10**fraction.length
          )
        else
          0
        end

      offset =
        if timezone == "Z"
          "+00:00"
        else
          offset_hour = timezone[1, 2].to_i
          offset_minute = timezone[3, 2].to_i

          unless offset_hour.between?(0, 23) &&
                 offset_minute.between?(0, 59)

            raise NormalisationError,
                  "Invalid timezone offset: #{attribute}"
          end

          "#{timezone[0, 3]}:#{timezone[3, 2]}"
        end

      timestamp = Time.new(
        year,
        month,
        day,
        hour,
        minute,
        second + fractional_second,
        offset
      ).utc

      unless timestamp.year.between?(1, 9999)
        raise NormalisationError,
              "Timestamp exceeds supported range: #{attribute}"
      end

      timestamp.freeze

    rescue RangeError, ArgumentError
      raise NormalisationError,
            "Invalid Generalised Time: #{attribute}"
    end
  end
end
