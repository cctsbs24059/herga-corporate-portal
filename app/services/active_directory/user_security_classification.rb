require "net/ldap"

module ActiveDirectory
  class UserSecurityClassification
    class ClassificationError < StandardError; end

    ACCOUNTDISABLE = 0x0002
    LOCKOUT = 0x0010
    PASSWD_NOTREQD = 0x0020
    DONT_EXPIRE_PASSWORD = 0x10000
    SMARTCARD_REQUIRED = 0x40000
    PASSWORD_EXPIRED = 0x800000

    MAX_UNSIGNED_32_BIT = 4_294_967_295
    MAX_SIGNED_INTEGER = 9_223_372_036_854_775_807

    FILETIME_TICKS_PER_SECOND = 10_000_000
    FILETIME_UNIX_EPOCH = 116_444_736_000_000_000

    MAX_SUPPORTED_FILETIME =
      (Time.utc(9999, 12, 31, 23, 59, 59).to_i *
        FILETIME_TICKS_PER_SECOND) + FILETIME_UNIX_EPOCH

    SECURITY_ATTRIBUTES = %i[
      account_enabled
      account_locked
      account_expired
      password_expired
      password_never_expires
      password_change_required
      password_not_required
      smartcard_required
    ].freeze

    SOURCE_ATTRIBUTES = %i[
      useraccountcontrol
      msds-user-account-control-computed
      accountexpires
      pwdlastset
    ].freeze

    def initialize(entry:, observed_at: Time.current)
      @entry = entry
      @observed_at = observed_at

      validate_context!
    end

    def call
      configured_uac = integer_value(
        :useraccountcontrol,
        maximum: MAX_UNSIGNED_32_BIT
      )

      computed_uac = integer_value(
        :"msds-user-account-control-computed",
        maximum: MAX_UNSIGNED_32_BIT
      )

      account_expires = integer_value(
        :accountexpires,
        maximum: MAX_SIGNED_INTEGER
      )

      password_last_set = integer_value(
        :pwdlastset,
        maximum: MAX_SIGNED_INTEGER
      )

      validate_filetime!(
        :accountexpires,
        account_expires,
        allow_never_expires: true
      )

      validate_filetime!(
        :pwdlastset,
        password_last_set
      )

      password_never_expires = flag_set?(
        configured_uac,
        DONT_EXPIRE_PASSWORD
      )

      {
        account_enabled: account_enabled?(configured_uac),

        account_locked: flag_set?(
          computed_uac,
          LOCKOUT
        ),

        account_expired: account_expired?(
          account_expires
        ),

        password_expired: flag_set?(
          computed_uac,
          PASSWORD_EXPIRED
        ),

        password_never_expires: password_never_expires,

        password_change_required: password_change_required?(
          password_last_set,
          password_never_expires
        ),

        password_not_required: flag_set?(
          configured_uac,
          PASSWD_NOTREQD
        ),

        smartcard_required: flag_set?(
          configured_uac,
          SMARTCARD_REQUIRED
        )
      }.freeze
    end

    private

    def validate_context!
      unless @entry.is_a?(Net::LDAP::Entry)
        raise ClassificationError,
              "Expected a Net::LDAP::Entry"
      end

      valid_time =
        @observed_at.is_a?(Time) ||
        @observed_at.is_a?(ActiveSupport::TimeWithZone)

      unless valid_time
        raise ClassificationError,
              "Invalid security observation timestamp"
      end

      unless @observed_at.year.between?(1601, 9999)
        raise ClassificationError,
              "Security observation timestamp outside supported range"
      end
    end

    def integer_value(attribute, maximum:)
      values = Array(@entry[attribute])

      return nil if values.empty?

      unless values.length == 1
        raise ClassificationError,
              "Multiple values for security attribute #{attribute}"
      end

      raw = values.first

      unless raw.is_a?(String) &&
             raw.ascii_only? &&
             raw.match?(/\A[0-9]+\z/)

        raise ClassificationError,
              "Invalid integer for security attribute #{attribute}"
      end

      value = Integer(raw, 10)

      unless value.between?(0, maximum)
        raise ClassificationError,
              "Security attribute #{attribute} outside supported range"
      end

      value
    rescue ArgumentError
      raise ClassificationError,
            "Invalid integer for security attribute #{attribute}"
    end

    def validate_filetime!(
      attribute,
      value,
      allow_never_expires: false
    )
      return if value.nil? || value.zero?

      if allow_never_expires && value == MAX_SIGNED_INTEGER
        return
      end

      if value > MAX_SUPPORTED_FILETIME
        raise ClassificationError,
              "Unsupported FILETIME for security attribute #{attribute}"
      end
    end

    def flag_set?(value, flag)
      return nil if value.nil?

      (value & flag) != 0
    end

    def account_enabled?(configured_uac)
      return nil if configured_uac.nil?

      (configured_uac & ACCOUNTDISABLE).zero?
    end

    def account_expired?(value)
      return nil if value.nil?

      return false if value.zero?
      return false if value == MAX_SIGNED_INTEGER

      observation_filetime =
        (@observed_at.to_r * FILETIME_TICKS_PER_SECOND) +
        FILETIME_UNIX_EPOCH

      value <= observation_filetime
    end

    def password_change_required?(
      password_last_set,
      password_never_expires
    )
      return nil if password_last_set.nil?
      return false if password_last_set.positive?
      return nil if password_never_expires.nil?

      !password_never_expires
    end
  end
end
