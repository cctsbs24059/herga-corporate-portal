module Cybersecurity
  class IncidentManagement
    class WorkflowConflict < StandardError; end

    TRANSITIONS = {
      "Reported" => "Triaged",
      "Triaged" => "Investigating",
      "Investigating" => "Contained",
      "Contained" => "Eradicated",
      "Eradicated" => "Recovered",
      "Recovered" => "UnderReview"
    }.freeze

    REQUIRED_EVIDENCE = {
      "Triaged" => "Detection",
      "Contained" => "Containment",
      "Eradicated" => "Eradication",
      "Recovered" => "Recovery",
      "UnderReview" => "PostIncidentReview"
    }.freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register!(title:, description:, category:, severity:,
                  business_impact:, owner_id:, detected_at:)
      authorize!(:manage)

      transaction do
        incident = CyberIncident.create!(
          title: title,
          description: description,
          category: category,
          severity: severity,
          business_impact: business_impact,
          owner: User.find(owner_id),
          registered_by: @actor,
          detected_at: parse_time(detected_at),
          reported_at: Time.current
        )

        event!(incident, "Registered",
          "Security incident registered",
          nil, "Reported")

        incident
      end
    end

    def classify!(id:, category:, severity:,
                  business_impact:, rationale:)
      authorize!(:manage)

      transaction do
        incident = CyberIncident.lock.find(id)
        require_open!(incident)
        require_owner!(incident)

        previous = {
          category: incident.category,
          severity: incident.severity,
          business_impact: incident.business_impact
        }

        incident.update!(
          category: category,
          severity: severity,
          business_impact: business_impact
        )

        event!(incident, "Reclassified",
          "#{rationale}\nPrevious: #{previous.to_json}\n" \
          "Current: #{incident.slice(:category, :severity, :business_impact).to_json}",
          incident.status, incident.status)

        incident
      end
    end

    def evidence!(id:, category:, title:, content:)
      authorize!(:manage)

      transaction do
        incident = CyberIncident.lock.find(id)
        require_open!(incident)

        require_owner!(incident)

        conflict!("Closure evidence requires independent verification") if
          category == "ClosureVerification"

        evidence = create_evidence!(
          incident, category, title, content
        )

        event!(incident, "EvidenceRecorded",
          "Evidence #{evidence.id} recorded: #{category}",
          incident.status, incident.status)

        evidence
      end
    end

    def advance!(id:, status:, rationale:)
      authorize!(:manage)

      transaction do
        incident = CyberIncident.lock.find(id)
        require_open!(incident)
        require_owner!(incident)

        previous = incident.status

        conflict!("Invalid incident lifecycle transition") unless
          TRANSITIONS[previous] == status

        category = REQUIRED_EVIDENCE[status]

        if category && !incident.cyber_incident_evidences
          .where(category: category).exists?
          conflict!("Required evidence: #{category}")
        end

        incident.update!(status: status)

        event!(incident, "StatusChanged",
          rationale, previous, status)

        incident
      end
    end

    def close!(id:, rationale:, verification:)
      authorize!(:approve)

      transaction do
        incident = CyberIncident.lock.find(id)

        conflict!("Post-incident review required") unless
          incident.status == "UnderReview"

        if [ incident.owner_id, incident.registered_by_id ]
          .include?(@actor.id)
          conflict!("Independent closure authority required")
        end

        create_evidence!(
          incident,
          "ClosureVerification",
          "Independent closure verification",
          verification
        )

        incident.update!(
          status: "Closed",
          closed_by: @actor,
          closed_at: Time.current
        )

        event!(incident, "Closed",
          rationale, "UnderReview", "Closed")

        incident
      end
    end

    def link!(id:, kind:, target_id:, rationale:)
      authorize!(:manage)

      transaction do
        incident = CyberIncident.lock.find(id)
        require_open!(incident)
        require_owner!(incident)

        classes = {
          "ci" => CmdbConfigurationItem,
          "finding" => CyberFinding,
          "ticket" => ItsmTicket,
          "change" => ChangeRequest,
          "risk" => GrcRisk
        }

        klass = classes[kind.to_s]
        conflict!("Unsupported enterprise link") unless klass

        target = klass.find(target_id)

        if target.is_a?(CmdbConfigurationItem)
          if target.status.blank? ||
             %w[Retired Decommissioned Disposed Deleted Archived]
               .include?(target.status) ||
             (target.respond_to?(:retired_at) &&
              target.retired_at.present?)
            conflict!("Ineligible configuration item")
          end
        end

        link = incident.cyber_incident_links.create!(
          target: target,
          linked_by: @actor,
          rationale: rationale
        )

        event!(incident, "EnterpriseLinked",
          "#{target.class.name} #{target.id}: #{rationale}",
          incident.status, incident.status)

        link
      end
    end

    private

    def create_evidence!(incident, category, title, content)
      conflict!("Evidence must contain 10 to 20000 characters") unless
        content.is_a?(String) &&
        content.strip.length.between?(10, 20_000)

      incident.cyber_incident_evidences.create!(
        category: category,
        title: title,
        content: content,
        content_sha256: Digest::SHA256.hexdigest(content),
        recorded_by: @actor,
        recorded_at: Time.current
      )
    end

    def parse_time(value)
      time = if value.respond_to?(:to_time)
        value.to_time
      else
        Time.zone.parse(value.to_s)
      end

      conflict!("Invalid detection timestamp") unless
        time && time <= Time.current

      time
    rescue ArgumentError, TypeError
      conflict!("Invalid detection timestamp")
    end

    def require_open!(incident)
      conflict!("Closed incident is protected") if
        incident.status == "Closed"
    end

    def require_owner!(incident)
      unless incident.owner_id == @actor.id
        raise Authorization::AccessDenied,
          "Incident owner required"
      end
    end

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def transaction
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(" \
          "#{VulnerabilityManagement::LOCK_KEY})"
        )

        yield
      end
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def event!(incident, action, rationale, previous, current)
      incident.cyber_incident_events.create!(
        actor: @actor,
        action: action,
        rationale: rationale,
        previous_status: previous,
        new_status: current,
        occurred_at: Time.current
      )
    end
  end
end
