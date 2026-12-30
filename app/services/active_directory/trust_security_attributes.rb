# frozen_string_literal: true

module ActiveDirectory
  class TrustSecurityAttributes
    UINT32_MAX = 4_294_967_295

    FLAGS = {
      non_transitive: 0x00000001,
      uplevel_only: 0x00000002,
      quarantined_domain: 0x00000004,
      forest_transitive: 0x00000008,
      cross_organisation: 0x00000010,
      within_forest: 0x00000020,
      treat_as_external: 0x00000040,
      uses_rc4_encryption: 0x00000080,
      uses_aes_keys: 0x00000100,
      no_tgt_delegation: 0x00000200,
      pim_trust: 0x00000400,
      enable_tgt_delegation: 0x00000800
    }.freeze

    KNOWN_MASK = FLAGS.values.reduce(0, :|)

    class InterpretationError < StandardError; end
    class InvalidAttributeError < InterpretationError; end

    Result = Struct.new(
      :classification,
      :raw_attributes,
      :flags,
      :unknown_bits,
      :intra_forest,
      :transitive,
      :forest_transitive,
      :selective_authentication,
      :sid_filtering_enabled,
      :tgt_delegation_configuration,
      :warnings,
      keyword_init: true
    ) do
      def flag_enabled?(name)
        flags.fetch(name)
      end

      def enabled_flags
        flags.select { |_, enabled| enabled }.keys.freeze
      end

      def unknown_attributes?
        !unknown_bits.zero?
      end

      def warnings?
        !warnings.empty?
      end

      def inventory_attributes
        {
          trust_attributes: raw_attributes,
          intra_forest: intra_forest,
          transitive: transitive,
          forest_transitive: forest_transitive,
          selective_authentication: selective_authentication,
          sid_filtering_enabled: sid_filtering_enabled
        }.freeze
      end
    end

    def initialize(
      trust_direction:,
      trust_type:,
      trust_attributes:
    )
      @classification = TrustClassification.new(
        trust_direction: trust_direction,
        trust_type: trust_type,
        trust_attributes: trust_attributes
      ).classify

      @raw_attributes = @classification.raw_attributes

    rescue TrustClassification::InvalidAttributeError => error
      raise InvalidAttributeError,
            error.message,
            cause: nil
    end

    def self.from_record(record)
      unless record.is_a?(TrustDiscovery::Record)
        raise InvalidAttributeError,
              "A trust discovery record is required"
      end

      new(
        trust_direction: record.trust_direction,
        trust_type: record.trust_type,
        trust_attributes: record.trust_attributes
      ).interpret
    end

    def interpret
      flags = FLAGS.transform_values do |mask|
        (@raw_attributes & mask) == mask
      end.freeze

      unknown_bits =
        @raw_attributes & (UINT32_MAX ^ KNOWN_MASK)

      warnings = @classification.warnings.dup

      unless unknown_bits.zero?
        warnings << format(
          "Uninterpreted trust attribute bits: 0x%08X",
          unknown_bits
        )
      end

      if flags[:non_transitive] &&
         (flags[:forest_transitive] || flags[:within_forest])
        warnings << "Conflicting transitivity attributes"
      end

      if flags[:no_tgt_delegation] &&
         flags[:enable_tgt_delegation]
        warnings << "Conflicting TGT delegation attributes"
      end

      if flags[:uses_rc4_encryption]
        warnings << "RC4 trust encryption flag present"
      end

      if flags[:treat_as_external] &&
         @classification.scope == "Forest"
        warnings << "Forest trust has external security treatment flag"
      end

      if flags[:pim_trust]
        warnings << "Privileged identity management trust flag present"
      end

      Result.new(
        classification: @classification,
        raw_attributes: @raw_attributes,
        flags: flags,
        unknown_bits: unknown_bits,
        intra_forest: interpret_intra_forest,
        transitive: interpret_transitivity(flags),
        forest_transitive: interpret_forest_transitivity(flags),
        selective_authentication: interpret_selective_authentication(flags),

        # Effective SID filtering cannot be established
        # from the quarantine bit alone.
        sid_filtering_enabled: nil,

        tgt_delegation_configuration:
          interpret_tgt_delegation(flags),

        warnings: warnings.uniq.map(&:freeze).freeze
      ).freeze
    end

    private

    def interpret_intra_forest
      case @classification.scope
      when "Intra-Forest"
        true
      when "Forest", "External", "Realm"
        false
      else
        nil
      end
    end

    def interpret_transitivity(flags)
      return nil unless @classification.known_scope?

      if flags[:non_transitive]
        return nil if flags[:within_forest] ||
                      flags[:forest_transitive]

        return false
      end

      case @classification.scope
      when "Intra-Forest", "Forest"
        true
      when "External"
        false
      else
        nil
      end
    end

    def interpret_forest_transitivity(flags)
      return nil unless @classification.known_scope?

      if flags[:forest_transitive] &&
         flags[:non_transitive]
        return nil
      end

      flags[:forest_transitive]
    end

    def interpret_selective_authentication(flags)
      return nil unless @classification.trust_type == "Uplevel"

      return nil unless %w[Forest External].include?(
        @classification.scope
      )

      return nil unless %w[Outbound Bidirectional].include?(
        @classification.direction
      )

      # This represents the observed cross-organisation
      # configuration indicator, not verified enforcement.
      flags[:cross_organisation]
    end

    def interpret_tgt_delegation(flags)
      disabled = flags[:no_tgt_delegation]
      enabled = flags[:enable_tgt_delegation]

      return "Conflicting" if disabled && enabled
      return "Explicitly Disabled" if disabled
      return "Explicitly Enabled" if enabled

      "Unspecified"
    end
  end
end
