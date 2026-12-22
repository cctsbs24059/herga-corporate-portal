# frozen_string_literal: true

module ActiveDirectory
  class GroupSecurityClassification
    class ClassificationError < StandardError; end

    UINT32_MASK = 0xFFFFFFFF
    INT32_MIN = -2_147_483_648
    UINT32_MAX = 4_294_967_295

    BUILTIN_FLAG = 0x00000001
    GLOBAL_FLAG = 0x00000002
    DOMAIN_LOCAL_FLAG = 0x00000004
    UNIVERSAL_FLAG = 0x00000008
    SECURITY_ENABLED_FLAG = 0x80000000

    CLASSIFICATION_ATTRIBUTES = %i[
      group_scope
      group_category
      security_enabled
      built_in
    ].freeze

    SUPPORTED_TYPES = {
      0x00000002 => [ "Global", "Distribution", false, false ],
      0x00000004 => [ "Domain Local", "Distribution", false, false ],
      0x00000008 => [ "Universal", "Distribution", false, false ],
      0x80000002 => [ "Global", "Security", true, false ],
      0x80000004 => [ "Domain Local", "Security", true, false ],
      0x80000008 => [ "Universal", "Security", true, false ],
      0x80000005 => [ "Builtin Local", "Security", true, true ]
    }.transform_values do |values|
      values.map(&:freeze).freeze
    end.freeze

    UNKNOWN_CLASSIFICATION = {
      group_scope: "Unknown".freeze,
      group_category: "Unknown".freeze,
      security_enabled: nil,
      built_in: nil
    }.freeze

    attr_reader :group_type

    def initialize(group_type:)
      @group_type = group_type

      validate_group_type!
    end

    def call
      return UNKNOWN_CLASSIFICATION if group_type.nil?

      values = SUPPORTED_TYPES[unsigned_group_type]

      return UNKNOWN_CLASSIFICATION unless values

      CLASSIFICATION_ATTRIBUTES.zip(values).to_h.freeze
    end

    def unsigned_group_type
      return nil if group_type.nil?

      group_type & UINT32_MASK
    end

    def hexadecimal_group_type
      return nil if group_type.nil?

      format("0x%08X", unsigned_group_type)
    end

    def recognised?
      return false if group_type.nil?

      SUPPORTED_TYPES.key?(unsigned_group_type)
    end

    private

    def validate_group_type!
      return if group_type.nil?

      unless group_type.is_a?(Integer)
        raise ClassificationError,
              "Group type must be an integer or nil"
      end

      unless group_type.between?(INT32_MIN, UINT32_MAX)
        raise ClassificationError,
              "Group type is outside the supported 32-bit range"
      end
    end
  end
end
