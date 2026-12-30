module Itsm
  class Audit
    def self.rationale!(value)
      text = value.to_s.strip

      unless text.length.between?(10, 2000)
        raise WorkflowConflict,
              "Rationale must contain 10 to 2000 characters"
      end

      text
    end

    def self.record!(
      ticket:, actor:, event_type:, description:,
      previous_values: {}, new_values: {}
    )
      ItsmTicketEvent.create!(
        itsm_ticket: ticket,
        actor: actor,
        event_type: event_type,
        description: description,
        occurred_at: Time.current,
        previous_values: previous_values,
        new_values: new_values
      )
    end
  end
end
