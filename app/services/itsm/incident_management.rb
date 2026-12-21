module Itsm
  class IncidentManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!
    end

    def register!(
      short_description:, description:,
      impact: "Medium", urgency: "Medium",
      requested_by_id: nil, category_id: nil,
      business_service_id: nil,
      detected_at: nil, symptoms: nil
    )
      authorize!

      ApplicationRecord.transaction do
        requester = requested_by_id ?
          User.find(requested_by_id) : @actor

        category = category_id ?
          ItsmCategory.active.find(category_id) : nil

        business_service = business_service_id ?
          CmdbBusinessService.find(business_service_id) : nil

        if business_service&.status == "Retired"
          raise WorkflowConflict, "Business service is retired"
        end

        if detected_at && detected_at > Time.current
          raise WorkflowConflict, "Detection cannot be in the future"
        end

        ticket = ItsmTicket.create!(
          ticket_type: "Incident",
          short_description: short_description,
          description: description,
          requested_by: requester,
          opened_by: @actor,
          impact: impact,
          urgency: urgency,
          itsm_category: category,
          cmdb_business_service: business_service
        )

        ItsmIncident.create!(
          itsm_ticket: ticket,
          detected_at: detected_at,
          symptoms: symptoms
        )

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "Created",
          description: "Incident registered",
          new_values: {
            ticket_number: ticket.ticket_number,
            status: ticket.status,
            priority: ticket.priority,
            requested_by_id: requester.id
          }
        )

        ticket
      end
    end

    def transition!(
      ticket_id:, status:, rationale:,
      resolution_summary: nil
    )
      authorize!
      rationale = Audit.rationale!(rationale)

      with_incident(ticket_id) do |ticket|
        previous = ticket.status

        unless LifecyclePolicy.allowed?(
          from: previous, to: status
        )
          raise WorkflowConflict,
                "Invalid transition: #{previous} to #{status}"
        end

        changes = { status: status }

        if status == "Assigned"
          unless ticket.itsm_assignment_group&.active?
            raise WorkflowConflict, "Active assignment group required"
          end
        end

        if status == "Resolved"
          summary = resolution_summary.to_s.strip

          unless summary.length.between?(10, 20000)
            raise WorkflowConflict, "Resolution summary required"
          end

          changes[:resolved_at] = Time.current
          changes[:resolution_summary] = summary
        end

        if status == "Closed"
          unless ticket.resolved_at &&
                 ticket.resolution_summary.present?
            raise WorkflowConflict, "Resolution evidence required"
          end

          changes[:closed_at] = Time.current
        end

        if previous == "Resolved" && status == "InProgress"
          changes[:resolved_at] = nil
          changes[:resolution_summary] = nil

          ticket.itsm_incident.update!(
            service_restored_at: nil
          )
        end

        if status == "InProgress"
          changes[:first_response_at] =
            ticket.first_response_at || Time.current
        end

        old_values = ticket.attributes.slice(
          *changes.keys.map(&:to_s)
        )

        ticket.update!(changes)

        if status == "Resolved"
          ticket.itsm_incident.update!(
            service_restored_at: ticket.resolved_at
          )
        end

        if LifecyclePolicy.terminal?(status)
          ticket.itsm_ticket_assignments
                .where(ended_at: nil)
                .update_all(
                  ended_at: Time.current,
                  updated_at: Time.current
                )
        end

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "StatusChanged",
          description: rationale,
          previous_values: old_values,
          new_values: ticket.attributes.slice(
            *changes.keys.map(&:to_s)
          )
        )

        ticket
      end
    end

    def reprioritize!(
      ticket_id:, impact:, urgency:, rationale:
    )
      authorize!
      rationale = Audit.rationale!(rationale)

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        previous = ticket.attributes.slice(
          "impact", "urgency", "priority"
        )

        ticket.update!(
          impact: impact,
          urgency: urgency
        )

        current = ticket.attributes.slice(
          "impact", "urgency", "priority"
        )

        if previous != current
          Audit.record!(
            ticket: ticket,
            actor: @actor,
            event_type: "PriorityChanged",
            description: rationale,
            previous_values: previous,
            new_values: current
          )
        end

        ticket
      end
    end

    def designate_major!(
      ticket_id:, major_incident:, rationale:
    )
      authorize!
      rationale = Audit.rationale!(rationale)

      unless [ true, false ].include?(major_incident)
        raise WorkflowConflict, "Boolean designation required"
      end

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        incident = ticket.itsm_incident
        previous = incident.major_incident

        if previous != major_incident
          incident.update!(
            major_incident: major_incident
          )

          Audit.record!(
            ticket: ticket,
            actor: @actor,
            event_type: "MajorIncidentDesignation",
            description: rationale,
            previous_values: {
              major_incident: previous
            },
            new_values: {
              major_incident: major_incident
            }
          )
        end

        ticket
      end
    end

    def assign!(
      ticket_id:, group_id:,
      assignee_id: nil, rationale:
    )
      authorize!
      rationale = Audit.rationale!(rationale)

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        if ticket.status == "Resolved"
          raise WorkflowConflict, "Reopen incident before assignment"
        end

        group = ItsmAssignmentGroup.active.lock.find(group_id)

        assignee = assignee_id ?
          User.find(assignee_id) : nil

        if assignee
          membership = ItsmGroupMembership.active.lock.find_by(
            itsm_assignment_group: group,
            user: assignee
          )

          unless membership
            raise WorkflowConflict, "Assignee is not an active group member"
          end
        end

        previous = ticket.attributes.slice(
          "itsm_assignment_group_id",
          "assigned_to_id",
          "status"
        )

        now = Time.current

        ticket.itsm_ticket_assignments
              .where(ended_at: nil)
              .update_all(
                ended_at: now,
                updated_at: now
              )

        ticket.update!(
          itsm_assignment_group: group,
          assigned_to: assignee,
          status: ticket.status == "New" ?
            "Assigned" : ticket.status
        )

        ItsmTicketAssignment.create!(
          itsm_ticket: ticket,
          itsm_assignment_group: group,
          assigned_to: assignee,
          assigned_by: @actor,
          assigned_at: now,
          reason: rationale
        )

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "AssignmentChanged",
          description: rationale,
          previous_values: previous,
          new_values: ticket.attributes.slice(
            "itsm_assignment_group_id",
            "assigned_to_id",
            "status"
          )
        )

        ticket
      end
    end

    def add_comment!(
      ticket_id:, body:, visibility: "Internal"
    )
      authorize!

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        comment = ItsmTicketComment.create!(
          itsm_ticket: ticket,
          author: @actor,
          body: body,
          visibility: visibility
        )

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "CommentAdded",
          description: "Incident communication recorded",
          new_values: {
            comment_id: comment.id,
            visibility: visibility
          }
        )

        comment
      end
    end

    def link_ci!(
      ticket_id:, ci_id:,
      relationship_type: "Affected", rationale:
    )
      authorize!
      rationale = Audit.rationale!(rationale)

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        ci = CmdbConfigurationItem.find(ci_id)

        if ci.retired?
          raise WorkflowConflict, "Retired CI cannot be linked"
        end

        link = ItsmTicketCi.create!(
          itsm_ticket: ticket,
          cmdb_configuration_item: ci,
          relationship_type: relationship_type,
          description: rationale
        )

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "ConfigurationItemLinked",
          description: rationale,
          new_values: {
            ci_id: ci.id,
            relationship_type: relationship_type
          }
        )

        link
      end
    end

    def unlink_ci!(ticket_id:, ci_id:, rationale:)
      authorize!
      rationale = Audit.rationale!(rationale)

      with_incident(ticket_id) do |ticket|
        ensure_mutable!(ticket)

        link = ticket.itsm_ticket_cis.find_by!(
          cmdb_configuration_item_id: ci_id
        )

        previous = {
          ci_id: link.cmdb_configuration_item_id,
          relationship_type: link.relationship_type
        }

        link.destroy!

        Audit.record!(
          ticket: ticket,
          actor: @actor,
          event_type: "ConfigurationItemUnlinked",
          description: rationale,
          previous_values: previous
        )

        ticket
      end
    end

    private

    def authorize!
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        manage: true
      )
    end

    def with_incident(id)
      ApplicationRecord.transaction do
        ticket = ItsmTicket.lock.find_by!(
          id: id,
          ticket_type: "Incident"
        )

        unless ticket.itsm_incident
          raise WorkflowConflict, "Incident detail record missing"
        end

        yield ticket
      end
    end

    def ensure_mutable!(ticket)
      if LifecyclePolicy.terminal?(ticket.status)
        raise WorkflowConflict, "Incident is closed or cancelled"
      end
    end
  end
end
