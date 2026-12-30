module Changes
  class ReviewGovernance
    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:change_read)
    end

    def review!(subject_type:, id:, objective_result:,
                service_impact:, summary:, verification_evidence:,
                lessons_learned:, corrective_actions:,
                recovery_disposition:)
      authorize!(:change_manage)

      with_subject(subject_type, id) do |subject, key|
        require_open!(key, subject.id)

        allowed = subject.is_a?(ChangeRequest) ?
          %w[Implemented Failed RolledBack] :
          %w[Deployed Failed RolledBack]

        unless allowed.include?(subject.status)
          conflict!("Implementation outcome required before review")
        end

        review = EnterpriseImplementationReview.create!(
          key => subject.id,
          reviewed_by: @actor,
          operational_outcome: subject.status,
          objective_result: objective_result,
          service_impact: service_impact,
          summary: evidence!(summary),
          verification_evidence: evidence!(verification_evidence),
          lessons_learned: evidence!(lessons_learned),
          corrective_actions: evidence!(corrective_actions),
          recovery_disposition: evidence!(recovery_disposition),
          context_snapshot: snapshot(subject),
          reviewed_at: Time.current
        )

        audit!(
          subject,
          "ImplementationReviewed",
          "Post-implementation review recorded",
          review_id: review.id,
          outcome: subject.status
        )

        review
      end
    end

    def close!(subject_type:, id:, review_id:, rationale:)
      authorize!(:change_approve)

      reason = evidence!(rationale)

      with_subject(subject_type, id) do |subject, key|
        require_open!(key, subject.id)

        unless %w[Implemented Deployed RolledBack].include?(subject.status)
          conflict!("Unresolved or incomplete implementation cannot close")
        end

        owner_id = subject.is_a?(ChangeRequest) ?
          subject.requested_by_id : subject.owner_id

        conflict!("Independent closure approval required") if
          owner_id == @actor.id

        review = EnterpriseImplementationReview
          .where(key => subject.id)
          .recent.first!

        unless review.id == review_id.to_i
          conflict!("Only the latest review may be approved")
        end

        unless review.operational_outcome == subject.status
          conflict!("A new review of the current outcome is required")
        end

        if review.reviewed_by_id == @actor.id
          conflict!("Review author cannot approve own review")
        end

        if review.service_impact == "Unknown"
          conflict!("Service impact must be established before closure")
        end

        if subject.is_a?(EnterpriseRelease)
          changes = subject.change_requests.order(:id).lock.to_a

          conflict!("Release must contain associated changes") if changes.empty?

          if subject.status == "Deployed" &&
             changes.any? { |change| change.status != "Implemented" }
            conflict!("Release change outcomes are inconsistent")
          end

          if changes.any? { |change|
            %w[Implementing Implemented Failed].include?(change.status) &&
              !EnterpriseGovernanceClosure.exists?(
                change_request_id: change.id
              )
          }
            conflict!("Associated implemented or failed changes require closure")
          end
        end

        closure = EnterpriseGovernanceClosure.create!(
          key => subject.id,
          enterprise_implementation_review: review,
          closed_by: @actor,
          operational_outcome: subject.status,
          rationale: reason,
          closed_at: Time.current
        )

        audit!(
          subject,
          "GovernanceClosed",
          reason.first(2000),
          closure_id: closure.id,
          review_id: review.id,
          retained_outcome: subject.status
        )

        closure
      end
    end

    private

    def authorize!(permission)
      Changes::Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def conflict!(message)
      raise Changes::WorkflowConflict, message
    end

    def evidence!(value)
      text = value.to_s.strip

      unless text.length.between?(10, 20000)
        conflict!("Evidence must contain 10 to 20000 characters")
      end

      text
    end

    def with_subject(subject_type, id)
      model, key = case subject_type.to_s
      when "change"
        [ ChangeRequest, :change_request_id ]
      when "release"
        [ EnterpriseRelease, :enterprise_release_id ]
      else
        conflict!("Invalid review subject")
      end

      model.transaction do
        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Changes::Scheduling::LOCK_KEY})"
        )

        ActiveRecord::Base.connection.execute(
          "SELECT pg_advisory_xact_lock(#{Releases::Governance::LOCK_KEY})"
        )

        subject = model.lock.find(id)

        yield subject, key
      end
    end

    def require_open!(key, id)
      if EnterpriseGovernanceClosure.exists?(key => id)
        conflict!("Governance record is already formally closed")
      end
    end

    def snapshot(subject)
      if subject.is_a?(ChangeRequest)
        {
          subject_type: "change",
          subject_id: subject.id,
          outcome: subject.status,
          risk_level: subject.risk_level,
          planned_start_at: subject.planned_start_at,
          planned_end_at: subject.planned_end_at,
          configuration_item_ids: subject.cmdb_configuration_items.ids,
          ticket_ids: subject.itsm_tickets.ids,
          business_service_id: subject.cmdb_business_service_id,
          implementation_records: subject.change_implementation_records
            .order(:id).map(&:attributes)
        }
      else
        {
          subject_type: "release",
          subject_id: subject.id,
          outcome: subject.status,
          planned_start_at: subject.planned_start_at,
          planned_end_at: subject.planned_end_at,
          deployment_started_at: subject.deployment_started_at,
          deployment_completed_at: subject.deployment_completed_at,
          associated_changes: subject.change_requests.order(:id).map do |change|
            {
              id: change.id,
              change_number: change.change_number,
              outcome: change.status
            }
          end
        }
      end
    end

    def audit!(subject, action, rationale, **details)
      if subject.is_a?(ChangeRequest)
        subject.change_events.create!(
          actor: @actor,
          action: action,
          rationale: rationale,
          previous_values: { status: subject.status },
          new_values: details.merge(status: subject.status),
          occurred_at: Time.current
        )
      else
        subject.enterprise_release_events.create!(
          actor: @actor,
          action: action,
          evidence: rationale,
          previous_values: { status: subject.status },
          new_values: details.merge(status: subject.status),
          occurred_at: Time.current
        )
      end
    end
  end
end
