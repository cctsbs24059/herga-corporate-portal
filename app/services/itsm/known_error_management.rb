module Itsm
  class KnownErrorManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def register!(ticket_id:, title:, description:, workaround:, rationale:)
      authorize!

      ItsmTicket.transaction do
        ticket = ItsmTicket.where(ticket_type: "Problem").lock.find(ticket_id)
        problem = ItsmProblem.lock.find_by!(itsm_ticket_id: ticket.id)

        if ticket.status == "Cancelled"
          raise WorkflowConflict, "Cancelled problem cannot create known errors"
        end

        reason = Audit.rationale!(rationale)

        error = problem.itsm_known_errors.create!(
          title: text!(title, 200),
          description: text!(description, 20000),
          workaround: text!(workaround, 20000),
          status: "Draft"
        )

        record!(ticket, "KnownErrorRegistered", reason, {}, error.attributes)

        error
      end
    end

    def transition!(error_id:, status:, rationale:)
      authorize!

      ItsmKnownError.transaction do
        reference = ItsmKnownError.find(error_id)
        problem = reference.itsm_problem
        ticket = ItsmTicket.lock.find(problem.itsm_ticket_id)

        problem.lock!
        error = ItsmKnownError.lock.find(error_id)

        reason = Audit.rationale!(rationale)
        previous = error.attributes

        allowed = {
          "Draft" => %w[Published Retired],
          "Published" => %w[Retired],
          "Retired" => []
        }

        unless allowed.fetch(error.status, []).include?(status)
          raise WorkflowConflict, "Invalid known error publication transition"
        end

        values = { status: status }

        if status == "Published"
          if ticket.status == "Cancelled" ||
             problem.root_cause.to_s.strip.length < 10 ||
             error.workaround.to_s.strip.length < 10
            raise WorkflowConflict, "Documented root cause and workaround required"
          end

          values[:published_by] = @actor
          values[:published_at] = Time.current
        end

        error.update!(values)

        record!(
          ticket, "KnownErrorStatusChanged",
          reason, previous, error.attributes
        )

        error
      end
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor, roles: @roles, manage: true
      )
    end

    def text!(value, maximum)
      text = value.to_s.strip

      unless text.length.between?(1, maximum)
        raise WorkflowConflict, "Invalid known error content"
      end

      text
    end

    def record!(ticket, type, reason, previous, current)
      Audit.record!(
        ticket: ticket,
        actor: @actor,
        event_type: type,
        description: reason,
        previous_values: previous,
        new_values: current
      )
    end
  end
end
