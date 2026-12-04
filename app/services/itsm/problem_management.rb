module Itsm
  class ProblemManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def register!(
      short_description:, description:,
      impact: "Medium", urgency: "Medium",
      category_id: nil, business_service_id: nil,
      incident_id: nil
    )
      authorize!

      ItsmTicket.transaction do
        category = ItsmCategory.active.find(category_id) if category_id.present?

        if category && category.ticket_type != "Problem"
          raise WorkflowConflict, "Invalid problem category"
        end

        service = CmdbBusinessService.find(business_service_id) if business_service_id.present?

        if service&.status == "Retired"
          raise WorkflowConflict, "Retired business service"
        end

        ticket = ItsmTicket.create!(
          ticket_type: "Problem",
          short_description: short_description,
          description: description,
          requested_by: @actor,
          opened_by: @actor,
          impact: impact,
          urgency: urgency,
          itsm_category: category,
          cmdb_business_service: service
        )

        ItsmProblem.create!(itsm_ticket: ticket)

        audit!(
          ticket, "Created", "Problem registered",
          {}, { status: ticket.status }
        )

        if incident_id.present?
          correlate!(
            ticket_id: ticket.id,
            incident_id: incident_id,
            rationale: "Reactive problem registration from incident"
          )
        end

        ticket
      end
    end

    def investigate!(
      ticket_id:, root_cause:, workaround:,
      permanent_resolution:, rationale:
    )
      with_problem(ticket_id) do |ticket, problem|
        mutable!(ticket)

        unless %w[Assigned InProgress Pending].include?(ticket.status)
          raise WorkflowConflict, "Problem investigation not permitted in current state"
        end

        reason = Audit.rationale!(rationale)

        values = {
          root_cause: optional_text(root_cause),
          workaround: optional_text(workaround),
          permanent_resolution: optional_text(permanent_resolution)
        }

        previous = problem.attributes.slice(
          "root_cause", "workaround", "permanent_resolution",
          "root_cause_identified_at"
        )

        if values[:root_cause] != problem.root_cause
          values[:root_cause_identified_at] =
            values[:root_cause].present? ? Time.current : nil
        end

        problem.update!(values)

        audit!(
          ticket, "ProblemInvestigationUpdated", reason,
          previous,
          problem.attributes.slice(*previous.keys)
        )

        problem
      end
    end

    def assign!(ticket_id:, group_id:, rationale:, assignee_id: nil)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)
        reason = Audit.rationale!(rationale)

        if ticket.status == "Resolved"
          raise WorkflowConflict, "Resolved problem cannot be reassigned"
        end

        group = ItsmAssignmentGroup.active.lock.find(group_id)
        assignee = User.find(assignee_id) if assignee_id.present?

        if assignee
          ItsmGroupMembership.active.lock.find_by!(
            itsm_assignment_group_id: group.id,
            user_id: assignee.id
          )
        end

        previous = ticket.attributes.slice(
          "itsm_assignment_group_id", "assigned_to_id", "status"
        )

        now = Time.current

        ticket.itsm_ticket_assignments.where(ended_at: nil)
              .update_all(ended_at: now, updated_at: now)

        ticket.update!(
          itsm_assignment_group: group,
          assigned_to: assignee,
          status: ticket.status == "New" ? "Assigned" : ticket.status
        )

        ItsmTicketAssignment.create!(
          itsm_ticket: ticket,
          itsm_assignment_group: group,
          assigned_to: assignee,
          assigned_by: @actor,
          assigned_at: now,
          reason: reason
        )

        audit!(
          ticket, "AssignmentChanged", reason,
          previous, ticket.attributes.slice(*previous.keys)
        )

        ticket
      end
    end

    def transition!(ticket_id:, status:, rationale:)
      with_problem(ticket_id) do |ticket, problem|
        reason = Audit.rationale!(rationale)

        unless LifecyclePolicy.allowed?(from: ticket.status, to: status)
          raise WorkflowConflict, "Invalid problem lifecycle transition"
        end

        previous = ticket.attributes.slice(
          "status", "resolved_at", "closed_at",
          "resolution_summary", "first_response_at"
        )

        values = { status: status }

        case status
        when "Assigned"
          unless ticket.itsm_assignment_group&.active?
            raise WorkflowConflict, "Active assignment group required"
          end
        when "InProgress"
          values[:first_response_at] = ticket.first_response_at || Time.current

          if ticket.status == "Resolved"
            values[:resolved_at] = nil
            values[:resolution_summary] = nil
          end
        when "Resolved"
          unless problem.root_cause.to_s.strip.length >= 10 &&
                 problem.permanent_resolution.to_s.strip.length >= 10
            raise WorkflowConflict, "Root cause and permanent resolution required"
          end

          values[:resolved_at] = Time.current
          values[:resolution_summary] = problem.permanent_resolution
        when "Closed"
          unless ticket.resolved_at && ticket.resolution_summary.present?
            raise WorkflowConflict, "Resolution evidence required"
          end

          values[:closed_at] = Time.current
        when "Cancelled"
          values[:closed_at] = Time.current
        end

        ticket.update!(values)

        if LifecyclePolicy.terminal?(status)
          ticket.itsm_ticket_assignments.where(ended_at: nil)
                .update_all(ended_at: Time.current, updated_at: Time.current)
        end

        audit!(
          ticket, "StatusChanged", reason,
          previous, ticket.attributes.slice(*previous.keys)
        )

        ticket
      end
    end

    def correlate!(ticket_id:, incident_id:, rationale:)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)
        reason = Audit.rationale!(rationale)

        incident = ItsmTicket.where(ticket_type: "Incident").find(incident_id)

        relationship = ItsmTicketRelationship.create!(
          source_ticket: incident,
          target_ticket: ticket,
          relationship_type: "Related",
          created_by: @actor,
          description: reason
        )

        audit!(
          ticket, "IncidentCorrelated", reason,
          {}, {
            incident_id: incident.id,
            relationship_id: relationship.id
          }
        )

        relationship
      end
    end

    def unlink_incident!(ticket_id:, incident_id:, rationale:)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)
        reason = Audit.rationale!(rationale)

        relationship = ItsmTicketRelationship.find_by!(
          source_ticket_id: incident_id,
          target_ticket_id: ticket.id,
          relationship_type: "Related"
        )

        previous = relationship.attributes

        relationship.destroy!

        audit!(ticket, "IncidentCorrelationRemoved", reason, previous, {})

        ticket
      end
    end

    def link_ci!(ticket_id:, ci_id:, rationale:)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)
        reason = Audit.rationale!(rationale)

        ci = CmdbConfigurationItem.find(ci_id)

        if ci.status == "Retired"
          raise WorkflowConflict, "Retired configuration item"
        end

        link = ItsmTicketCi.create!(
          itsm_ticket: ticket,
          cmdb_configuration_item: ci,
          relationship_type: "Affected",
          description: reason
        )

        audit!(
          ticket, "ConfigurationItemLinked", reason,
          {}, { ci_id: ci.id, link_id: link.id }
        )

        link
      end
    end

    def unlink_ci!(ticket_id:, ci_id:, rationale:)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)
        reason = Audit.rationale!(rationale)

        link = ticket.itsm_ticket_cis.find_by!(
          cmdb_configuration_item_id: ci_id
        )

        previous = link.attributes
        link.destroy!

        audit!(ticket, "ConfigurationItemUnlinked", reason, previous, {})

        ticket
      end
    end

    def add_comment!(ticket_id:, body:)
      with_problem(ticket_id) do |ticket, _problem|
        mutable!(ticket)

        comment = ItsmTicketComment.create!(
          itsm_ticket: ticket,
          author: @actor,
          body: required_text(body),
          visibility: "Internal"
        )

        audit!(
          ticket, "CommentAdded", "Internal investigation note added",
          {}, { comment_id: comment.id, visibility: "Internal" }
        )

        comment
      end
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor, roles: @roles, manage: true
      )
    end

    def with_problem(ticket_id)
      authorize!

      ItsmTicket.transaction do
        ticket = ItsmTicket.where(ticket_type: "Problem").lock.find(ticket_id)
        problem = ItsmProblem.lock.find_by!(itsm_ticket_id: ticket.id)

        yield ticket, problem
      end
    end

    def mutable!(ticket)
      if LifecyclePolicy.terminal?(ticket.status)
        raise WorkflowConflict, "Terminal problem cannot be modified"
      end
    end

    def optional_text(value)
      text = value.to_s.strip

      if text.length > 20000
        raise WorkflowConflict, "Investigation text exceeds permitted length"
      end

      text.presence
    end

    def required_text(value)
      optional_text(value) ||
        raise(WorkflowConflict, "Text is required")
    end

    def audit!(ticket, type, description, previous, current)
      Audit.record!(
        ticket: ticket,
        actor: @actor,
        event_type: type,
        description: description,
        previous_values: previous,
        new_values: current
      )
    end
  end
end
