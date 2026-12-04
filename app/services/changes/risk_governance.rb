module Changes
  class RiskGovernance
    def self.classify(score)
      case score
      when 1..4 then "Low"
      when 5..11 then "Medium"
      when 12..19 then "High"
      when 20..25 then "Critical"
      else
        raise WorkflowConflict, "Invalid risk score"
      end
    end

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
    end

    def assess!(id:, likelihood:, impact:, rationale:, mitigation:)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: :change_manage
      )

      likelihood = dimension!(likelihood)
      impact = dimension!(impact)

      score = likelihood * impact
      level = self.class.classify(score)

      reason = rationale.to_s.strip

      ChangeRequest.transaction do
        change = ChangeRequest.lock.find(id)

        unless change.status == "Draft"
          raise WorkflowConflict, "Risk assessment requires a draft"
        end

        unless change.change_configuration_items.exists?
          raise WorkflowConflict, "Affected configuration item required"
        end

        if change.cmdb_configuration_items.where(status: "Retired").exists?
          raise WorkflowConflict, "Retired configuration item"
        end

        evidence = ImpactEvidence.call(change: change)

        assessment = change.change_risk_assessment ||
          change.build_change_risk_assessment

        previous = assessment.attributes.slice(
          "likelihood", "impact", "score", "risk_level"
        )

        assessment.update!(
          assessed_by: @actor,
          likelihood: likelihood,
          impact: impact,
          score: score,
          risk_level: level,
          rationale: reason,
          mitigation: mitigation.to_s.strip,
          impact_evidence: evidence,
          assessed_at: Time.current
        )

        change.update!(risk_level: level)

        change.change_events.create!(
          actor: @actor,
          action: "RiskAssessed",
          rationale: reason,
          previous_values: previous,
          new_values: assessment.attributes.slice(
            "likelihood", "impact", "score", "risk_level"
          ),
          occurred_at: Time.current
        )

        assessment
      end
    end

    private

    def dimension!(value)
      text = value.to_s

      unless text.match?(/\A[1-5]\z/)
        raise WorkflowConflict, "Risk dimension must be 1-5"
      end

      text.to_i
    end
  end
end
