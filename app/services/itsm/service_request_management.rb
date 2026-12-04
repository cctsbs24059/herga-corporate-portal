module Itsm
  class ServiceRequestManagement
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:self_service)
    end

    def available_catalogue
      authorize!(:self_service)

      ItsmServiceCatalogueItem.published
        .joins(:itsm_assignment_group)
        .where(itsm_assignment_groups: { active: true })
        .left_joins(:cmdb_business_service)
        .where(
          "cmdb_business_services.id IS NULL OR " \
          "cmdb_business_services.status <> ?",
          "Retired"
        )
        .order(:name)
    end

    def own_requests
      authorize!(:self_service)

      request_scope.where(requested_by_id: @actor.id)
    end

    def enterprise_requests
      authorize!(:read)
      request_scope
    end

    def submit!(catalogue_item_id:, description:)
      authorize!(:self_service)

      body = required_text!(description, 10, 20000)

      ApplicationRecord.transaction do
        item = available_catalogue
          .lock("FOR UPDATE OF itsm_service_catalogue_items")
          .find(catalogue_item_id)

        group = ItsmAssignmentGroup.lock.find(
          item.itsm_assignment_group_id
        )

        unless group.active?
          raise WorkflowConflict, "Support group is inactive"
        end

        approval = item.approval_required? ?
          "Pending" : "NotRequired"

        ticket = ItsmTicket.create!(
          ticket_type: "ServiceRequest",
          short_description: item.name.to_s.first(200),
          description: body,
          requested_by: @actor,
          opened_by: @actor,
          cmdb_business_service: item.cmdb_business_service,
          impact: "Medium",
          urgency: "Medium",
          status: approval == "Pending" ? "Pending" : "New",
          metadata: {
            "catalogue_code" => item.code,
            "catalogue_name" => item.name,
            "approval_required" => item.approval_required?,
            "catalogue_group_id" => group.id
          }
        )

        ItsmServiceRequest.create!(
          itsm_ticket: ticket,
          itsm_service_catalogue_item: item,
          approval_status: approval
        )

        audit!(
          ticket, "RequestSubmitted",
          "Service request submitted",
          {}, {
            status: ticket.status,
            approval_status: approval,
            catalogue_item_id: item.id
          }
        )

        ticket
      end
    end

    def decide!(ticket_id:, decision:, rationale:)
      authorize!(:approve)
      reason = required_text!(rationale, 10, 2000)

      unless %w[Approve Reject].include?(decision)
        raise ArgumentError, "Invalid approval decision"
      end

      with_request(ticket_id) do |ticket, request|
        unless request.approval_status == "Pending" &&
               ticket.status == "Pending"
          raise WorkflowConflict, "Request is not awaiting approval"
        end

        if ticket.requested_by_id == @actor.id
          raise AccessDenied, "Self-approval is prohibited"
        end

        previous = {
          status: ticket.status,
          approval_status: request.approval_status
        }

        approved = decision == "Approve"

        request.update!(
          approval_status: approved ? "Approved" : "Rejected"
        )

        ticket.update!(
          status: approved ? "New" : "Cancelled",
          closed_at: approved ? nil : Time.current
        )

        audit!(
          ticket, "RequestApprovalDecision", reason,
          previous, {
            status: ticket.status,
            approval_status: request.approval_status
          }
        )

        ticket
      end
    end

    def assign!(ticket_id:, group_id:, assignee_id: nil,
                rationale:)
      authorize!(:manage)
      reason = required_text!(rationale, 10, 2000)

      with_request(ticket_id) do |ticket, request|
        approved!(request)

        unless %w[New Assigned InProgress].include?(ticket.status)
          raise WorkflowConflict, "Request cannot be assigned"
        end

        group = ItsmAssignmentGroup.active.lock.find(group_id)

        assignee = assignee_id ? User.find(assignee_id) : nil

        if assignee
          membership = ItsmGroupMembership.active.lock.find_by(
            itsm_assignment_group: group,
            user: assignee
          )

          unless membership
            raise WorkflowConflict, "Technician is not an active member"
          end
        end

        previous = {
          status: ticket.status,
          group_id: ticket.itsm_assignment_group_id,
          assignee_id: ticket.assigned_to_id
        }

        now = Time.current

        end_assignments!(ticket, now)

        ticket.update!(
          itsm_assignment_group: group,
          assigned_to: assignee,
          status: ticket.status == "InProgress" ?
            "InProgress" : "Assigned"
        )

        ticket.itsm_ticket_assignments.create!(
          itsm_assignment_group: group,
          assigned_to: assignee,
          assigned_by: @actor,
          assigned_at: now,
          reason: reason
        )

        audit!(
          ticket, "RequestAssigned", reason,
          previous, {
            status: ticket.status,
            group_id: group.id,
            assignee_id: assignee&.id
          }
        )

        ticket
      end
    end

    def transition!(ticket_id:, status:, rationale:,
                    fulfilment_summary: nil)
      authorize!(:manage)
      reason = required_text!(rationale, 10, 2000)

      with_request(ticket_id) do |ticket, request|
        approved!(request)

        allowed = {
          "New" => %w[Cancelled],
          "Assigned" => %w[InProgress Cancelled],
          "InProgress" => %w[Resolved Cancelled],
          "Resolved" => %w[Closed]
        }.fetch(ticket.status, [])

        unless allowed.include?(status)
          raise WorkflowConflict, "Invalid request transition"
        end

        previous = { status: ticket.status }
        now = Time.current
        values = { status: status }

        case status
        when "InProgress"
          unless ticket.itsm_assignment_group&.active?
            raise WorkflowConflict, "Active assignment required"
          end

          values[:first_response_at] =
            ticket.first_response_at || now

        when "Resolved"
          summary = required_text!(
            fulfilment_summary, 10, 20000
          )

          values[:resolution_summary] = summary
          values[:resolved_at] = now

          request.update!(
            fulfilment_summary: summary,
            fulfilled_at: now
          )

        when "Closed", "Cancelled"
          values[:closed_at] = now
          end_assignments!(ticket, now)
        end

        ticket.update!(values)

        audit_values = { status: ticket.status }

        if status == "Resolved"
          audit_values[:fulfilled_at] = request.fulfilled_at
        end

        audit!(
          ticket, "RequestStatusChanged", reason,
          previous, audit_values
        )

        ticket
      end
    end

    def cancel_own!(ticket_id:, rationale:)
      authorize!(:self_service)
      reason = required_text!(rationale, 10, 2000)

      ApplicationRecord.transaction do
        ticket = own_requests.lock.find(ticket_id)

        unless %w[New Pending].include?(ticket.status)
          raise WorkflowConflict, "Request can no longer be withdrawn"
        end

        previous = { status: ticket.status }

        ticket.update!(
          status: "Cancelled",
          closed_at: Time.current
        )

        audit!(
          ticket, "RequestWithdrawn", reason,
          previous, { status: "Cancelled" }
        )

        ticket
      end
    end

    def add_comment!(ticket_id:, body:, visibility: "Public",
                     management: false)
      authorize!(management ? :manage : :self_service)

      text = required_text!(body, 1, 20000)

      unless %w[Public Internal].include?(visibility)
        raise ArgumentError, "Invalid comment visibility"
      end

      if !management && visibility != "Public"
        raise AccessDenied, "Internal notes are restricted"
      end

      ApplicationRecord.transaction do
        scope = management ? request_scope : own_requests
        ticket = scope.lock.find(ticket_id)

        if %w[Closed Cancelled].include?(ticket.status)
          raise WorkflowConflict, "Request is closed"
        end

        comment = ticket.itsm_ticket_comments.create!(
          author: @actor,
          body: text,
          visibility: visibility
        )

        audit!(
          ticket, "RequestCommunicationAdded",
          "Request communication recorded",
          {}, {
            comment_id: comment.id,
            visibility: visibility
          }
        )

        comment
      end
    end

    def own_public_comments(ticket_id:)
      ticket = own_requests.find(ticket_id)

      ticket.itsm_ticket_comments.where(
        visibility: "Public"
      ).order(created_at: :desc)
    end

    def link_ci!(ticket_id:, ci_id:, rationale:)
      authorize!(:manage)
      reason = required_text!(rationale, 10, 2000)

      with_request(ticket_id) do |ticket, request|
        approved!(request)

        if %w[Resolved Closed Cancelled].include?(ticket.status)
          raise WorkflowConflict, "Request is not mutable"
        end

        ci = CmdbConfigurationItem.where.not(
          status: "Retired"
        ).find(ci_id)

        link = ticket.itsm_ticket_cis.create!(
          cmdb_configuration_item: ci,
          relationship_type: "Affected",
          description: reason
        )

        audit!(
          ticket, "RequestConfigurationItemLinked", reason,
          {}, { ci_id: ci.id }
        )

        link
      end
    end

    private

    def authorize!(permission)
      RequestAuthorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def request_scope
      ItsmTicket.where(ticket_type: "ServiceRequest")
    end

    def with_request(id)
      ApplicationRecord.transaction do
        ticket = request_scope.lock.find(id)

        request = ItsmServiceRequest.lock.find_by!(
          itsm_ticket_id: ticket.id
        )

        yield ticket, request
      end
    end

    def approved!(request)
      unless %w[Approved NotRequired].include?(
        request.approval_status
      )
        raise WorkflowConflict, "Request approval is outstanding"
      end
    end

    def required_text!(value, minimum, maximum)
      text = value.to_s.strip

      unless text.length.between?(minimum, maximum)
        raise ArgumentError, "Invalid text length"
      end

      text
    end

    def end_assignments!(ticket, now)
      ticket.itsm_ticket_assignments.where(
        ended_at: nil
      ).find_each do |assignment|
        assignment.update!(ended_at: now)
      end
    end

    def audit!(ticket, event_type, description,
               previous_values, new_values)
      ticket.itsm_ticket_events.create!(
        actor: @actor,
        event_type: event_type,
        description: description,
        previous_values: previous_values,
        new_values: new_values,
        occurred_at: Time.current
      )
    end
  end
end
