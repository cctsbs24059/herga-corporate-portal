# frozen_string_literal: true

module ActiveDirectory
  class TrustClassification
    UINT32_MAX = 4_294_967_295

    DIRECTION_MAP = {
      0 => "Disabled",
      1 => "Inbound",
      2 => "Outbound",
      3 => "Bidirectional"
    }.freeze

    TYPE_MAP = {
      1 => "Downlevel",
      2 => "Uplevel",
      3 => "MIT",
      4 => "DCE"
    }.freeze

    NON_TRANSITIVE = 0x00000001
    FOREST_TRANSITIVE = 0x00000008
    WITHIN_FOREST = 0x00000020
    TREAT_AS_EXTERNAL = 0x00000040

    class ClassificationError < StandardError; end
    class InvalidAttributeError < ClassificationError; end

    Result = Struct.new(
      :direction,
      :trust_type,
      :scope,
      :raw_direction,
      :raw_type,
      :raw_attributes,
      :warnings,
      keyword_init: true
    ) do
      def known_direction?
        direction != "Unknown"
      end

      def known_type?
        trust_type != "Unknown"
      end

      def known_scope?
        scope != "Unknown"
      end

      def fully_classified?
        known_direction? &&
          known_type? &&
          known_scope? &&
          warnings.empty?
      end
    end

    def initialize(
      trust_direction:,
      trust_type:,
      trust_attributes:
    )
      @raw_direction = validate_uint32!(
        trust_direction,
        "trustDirection"
      )

      @raw_type = validate_uint32!(
        trust_type,
        "trustType"
      )

      @raw_attributes = validate_uint32!(
        trust_attributes,
        "trustAttributes"
      )
    end

    def self.from_record(record)
      unless record.is_a?(
        TrustDiscovery::Record
      )
        raise InvalidAttributeError,
              "A trust discovery record is required"
      end

      new(
        trust_direction: record.trust_direction,
        trust_type: record.trust_type,
        trust_attributes: record.trust_attributes
      ).classify
    end

    def classify
      warnings = []

      direction = DIRECTION_MAP.fetch(
        @raw_direction,
        "Unknown"
      )

      trust_type = TYPE_MAP.fetch(
        @raw_type,
        "Unknown"
      )

      if direction == "Unknown"
        warnings << "Unknown trust direction"
      end

      if trust_type == "Unknown"
        warnings << "Unknown trust type"
      end

      scope = classify_scope(
        trust_type,
        warnings
      )

      Result.new(
        direction: direction,
        trust_type: trust_type,
        scope: scope,
        raw_direction: @raw_direction,
        raw_type: @raw_type,
        raw_attributes: @raw_attributes,
        warnings: warnings.map(&:freeze).freeze
      ).freeze
    end

    private

    def validate_uint32!(value, attribute_name)
      unless value.is_a?(Integer) &&
             value.between?(0, UINT32_MAX)
        raise InvalidAttributeError,
              "#{attribute_name} must be an unsigned 32-bit integer"
      end

      value
    end

    def flag_set?(flag)
      (@raw_attributes & flag) == flag
    end

    def classify_scope(trust_type, warnings)
      within_forest = flag_set?(WITHIN_FOREST)
      forest_transitive = flag_set?(FOREST_TRANSITIVE)

      if within_forest && forest_transitive
        warnings << "Conflicting forest scope attributes"
        return "Unknown"
      end

      if trust_type == "Unknown"
        return "Unknown"
      end

      if %w[MIT DCE].include?(trust_type)
        if within_forest || forest_transitive
          warnings << "Realm trust has conflicting forest attributes"
          return "Unknown"
        end

        return "Realm"
      end

      if trust_type == "Downlevel"
        if within_forest || forest_transitive
          warnings << "Downlevel trust has conflicting forest attributes"
          return "Unknown"
        end

        return "External"
      end

      if trust_type == "Uplevel"
        if within_forest
          return "Intra-Forest"
        end

        if forest_transitive
          return "Forest"
        end

        return "External"
      end

      "Unknown"
    end
  end
end
