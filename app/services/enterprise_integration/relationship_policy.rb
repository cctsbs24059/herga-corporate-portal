module EnterpriseIntegration
  class RelationshipPolicy
    RULES = {
      "hosted_on" => {
        name: "Hosted on",
        inverse_name: "Hosts",
        direction: "TargetToSource"
      }.freeze,
      "runs_on" => {
        name: "Runs on",
        inverse_name: "Hosts",
        direction: "TargetToSource"
      }.freeze
    }.freeze

    def self.call(code:, source_id:, target_id:,
                  status:, active:, directional:,
                  name:, inverse_name:)
      rule = RULES[code.to_s]

      return nil unless rule
      return nil unless status == "Active"
      return nil unless active == true
      return nil unless directional == true

      return nil unless name == rule.fetch(:name)
      return nil unless inverse_name == rule.fetch(:inverse_name)

      return nil unless [ source_id, target_id ].all? do |id|
        id.is_a?(Integer) && id.positive?
      end

      return nil if source_id == target_id

      {
        provider_id: target_id,
        dependent_id: source_id
      }
    end

    def self.codes
      RULES.keys
    end

    def self.status
      "ProvisionalAdvisory"
    end
  end
end
