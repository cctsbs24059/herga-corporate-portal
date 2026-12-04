module Itsm
  class AdministrationAudit
    def self.record!(actor:, subject:, action:, rationale:,
                     previous_values: {}, new_values: {})
      ItsmAdministrationEvent.create!(
        actor: actor,
        subject_type: subject.class.name,
        subject_id: subject.id,
        action: action,
        rationale: Audit.rationale!(rationale),
        previous_values: previous_values,
        new_values: new_values,
        occurred_at: Time.current
      )
    end
  end
end
