# frozen_string_literal: true

module InfrastructureServices
  class PropertySanitizer
    SENSITIVE_KEY = /
      password |
      passwd |
      passphrase |
      credential |
      secret |
      token |
      private[\s_-]*key |
      api[\s_-]*key |
      access[\s_-]*key |
      connection[\s_-]*string |
      authorization |
      community[\s_-]*string
    /ix

    MAX_DEPTH = 20

    def self.call(value, depth: 0)
      return "[Depth limit exceeded]" if depth > MAX_DEPTH

      case value
      when Hash
        value.each_with_object({}) do |(key, item), result|
          result[key] =
            if key.to_s.match?(SENSITIVE_KEY)
              "[REDACTED]"
            else
              call(item, depth: depth + 1)
            end
        end
      when Array
        value.map { |item| call(item, depth: depth + 1) }
      else
        value
      end
    end
  end
end
