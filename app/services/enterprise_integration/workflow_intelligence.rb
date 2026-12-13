module EnterpriseIntegration
  class WorkflowIntelligence
    SAMPLE_LIMIT = 25
    RELATIONSHIP_LIMIT = 100

    def self.call
      new.call
    end

    def call
      incidents = ItsmTicket.where(
        id: ItsmIncident.select(:itsm_ticket_id)
      )

      problems = ItsmTicket.where(
        id: ItsmProblem.select(:itsm_ticket_id)
      )

      recent_incidents = incidents.where(
        created_at: WorkflowPolicy::RECURRENCE_DAYS.days.ago..
      )

      recurrence = ItsmTicketCi
        .where(itsm_ticket_id: recent_incidents.select(:id))
        .group(:cmdb_configuration_item_id)
        .having("COUNT(DISTINCT itsm_ticket_id) >= ?",
                WorkflowPolicy::RECURRENCE_THRESHOLD)

      recurrence_total = recurrence.count.size

      recurrence_rows = recurrence
        .order(Arel.sql("COUNT(DISTINCT itsm_ticket_id) DESC"))
        .order(:cmdb_configuration_item_id)
        .limit(SAMPLE_LIMIT)
        .distinct
        .count(:itsm_ticket_id)

      {
        policy_version: WorkflowPolicy::VERSION,
        generated_at: Time.current.iso8601,
        totals: {
          tickets: ItsmTicket.count,
          incidents: incidents.count,
          problems: problems.count,
          changes: ChangeRequest.count,
          incident_ci_coverage: incidents.where(
            id: ItsmTicketCi.select(:itsm_ticket_id)
          ).count,
          incident_change_coverage: incidents.where(
            id: ChangeTicketLink.select(:itsm_ticket_id)
          ).count,
          recurrence_candidates: recurrence_total,
          changes_with_risk_assessment: ChangeRequest.where(
            id: ChangeRiskAssessment.select(:change_request_id)
          ).count,
          changes_with_plan: ChangeRequest.where(
            id: ChangePlan.select(:change_request_id)
          ).count
        },
        incident_statuses: incidents.group(:status).count,
        incident_priorities: incidents.group(:priority).count,
        problem_statuses: problems.group(:status).count,
        change_statuses: ChangeRequest.group(:status).count,
        incidents: incidents.order(id: :desc)
          .limit(SAMPLE_LIMIT).readonly.map { |ticket| investigate(ticket) },
        recurrence_candidates: recurrence_rows.map do |ci_id, count|
          recurrence_context(ci_id, count)
        end,
        changes: ChangeRequest.order(id: :desc)
          .limit(SAMPLE_LIMIT).readonly.map { |change| change_context(change) },
        sample_limit: SAMPLE_LIMIT,
        relationship_limit: RELATIONSHIP_LIMIT,
        recurrence_days: WorkflowPolicy::RECURRENCE_DAYS,
        recurrence_threshold: WorkflowPolicy::RECURRENCE_THRESHOLD,
        automatic_incident_creation: false,
        automatic_problem_creation: false,
        automatic_change_creation: false,
        automatic_priority_assignment: false,
        automatic_closure: false,
        read_only: true,
        qualifications: [
          "Shared configuration items indicate recurrence candidates, not a common root cause.",
          "Direct service relationships indicate potential exposure, not confirmed service disruption.",
          "Linked changes do not establish successful remediation.",
          "Recovery requires independently verified incident-specific evidence.",
          "This interface does not execute workflow transitions."
        ]
      }
    end

    def investigate(ticket)
      unless ticket.is_a?(ItsmTicket)
        raise ArgumentError, "Expected ItsmTicket"
      end

      unless ItsmIncident.exists?(itsm_ticket_id: ticket.id)
        raise ArgumentError, "Ticket is not a registered incident"
      end

      ci_scope = ItsmTicketCi.where(itsm_ticket_id: ticket.id)
      ci_ids = bounded_ids(ci_scope, :cmdb_configuration_item_id)

      service_scope = CmdbServiceDependency.where(
        cmdb_configuration_item_id:
          ci_scope.select(:cmdb_configuration_item_id)
      )

      change_scope = ChangeTicketLink.where(itsm_ticket_id: ticket.id)
      change_ids = bounded_ids(change_scope, :change_request_id)

      problem_scope = ItsmTicketCi.where(
        cmdb_configuration_item_id:
          ci_scope.select(:cmdb_configuration_item_id),
        itsm_ticket_id: ItsmProblem.select(:itsm_ticket_id)
      )

      {
        ticket_id: ticket.id,
        status: ticket.status,
        priority: ticket.priority,
        configuration_item_ids: ci_ids,
        configuration_item_count:
          ci_scope.distinct.count(:cmdb_configuration_item_id),
        business_service_ids:
          bounded_ids(service_scope, :cmdb_business_service_id),
        business_service_count:
          service_scope.distinct.count(:cmdb_business_service_id),
        related_problem_ticket_ids:
          bounded_ids(problem_scope, :itsm_ticket_id),
        linked_change_ids: change_ids,
        linked_change_count:
          change_scope.distinct.count(:change_request_id),
        escalation_count: EnterpriseEscalationRecord.where(
          itsm_ticket_id: ticket.id
        ).count,
        ticket_event_count: ItsmTicketEvent.where(
          itsm_ticket_id: ticket.id
        ).count,
        closure_review: WorkflowPolicy.closure_review(
          configuration_item_count:
            ci_scope.distinct.count(:cmdb_configuration_item_id),
          linked_change_count:
            change_scope.distinct.count(:change_request_id)
        ),
        recovery_verified: false,
        relationship_scope: "RegisteredDirectRelationships",
        read_only: true
      }
    end

    def recurrence_context(ci_id, incident_count)
      problem_links = ItsmTicketCi.where(
        cmdb_configuration_item_id: ci_id,
        itsm_ticket_id: ItsmProblem.select(:itsm_ticket_id)
      )

      {
        configuration_item_id: ci_id,
        incident_count: incident_count,
        related_problem_ticket_ids:
          bounded_ids(problem_links, :itsm_ticket_id),
        decision: problem_links.exists? ?
          "ExistingProblemReview" : "ProblemCandidateReview",
        common_root_cause_established: false,
        automatic_problem_creation: false
      }
    end

    def change_context(change)
      risk = change.change_risk_assessment
      links = ChangeTicketLink.where(change_request_id: change.id)
      ci_links = ChangeConfigurationItem.where(
        change_request_id: change.id
      )

      {
        change_id: change.id,
        status: change.status,
        linked_ticket_ids: bounded_ids(links, :itsm_ticket_id),
        linked_incident_ticket_ids: bounded_ids(
          links.where(itsm_ticket_id: ItsmIncident.select(:itsm_ticket_id)),
          :itsm_ticket_id
        ),
        configuration_item_ids:
          bounded_ids(ci_links, :cmdb_configuration_item_id),
        review: WorkflowPolicy.change_review(
          risk_level: risk&.risk_level,
          plan_present: change.change_plan.present?,
          implementation_count: ChangeImplementationRecord.where(
            change_request_id: change.id
          ).count
        ),
        read_only: true
      }
    end

    private

    def bounded_ids(scope, column)
      scope.where.not(column => nil)
        .reorder(column)
        .distinct
        .limit(RELATIONSHIP_LIMIT)
        .pluck(column)
    end
  end
end
