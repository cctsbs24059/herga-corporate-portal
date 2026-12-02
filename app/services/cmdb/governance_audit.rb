module Cmdb
  class GovernanceAudit
    def self.validate_rationale!(rationale)
      value = rationale.to_s.strip

      unless value.length.between?(10, 2000)
        raise ArgumentError,
              "Rationale must contain 10 to 2000 characters"
      end

      value
    end

    def self.record!(
      actor:,
      subject:,
      action:,
      rationale:,
      previous_values:,
      new_values:
    )
      CmdbGovernanceEvent.create!(
        actor: actor,
        subject_type: subject.class.name,
        subject_id: subject.id,
        action: action,
        rationale: validate_rationale!(rationale),
        previous_values: previous_values,
        new_values: new_values,
        occurred_at: Time.current
      )
    end
  end
end
