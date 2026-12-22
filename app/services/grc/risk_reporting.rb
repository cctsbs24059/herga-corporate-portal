# frozen_string_literal: true

module Grc
  class RiskReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :grc_read
      )
    end

    def call(now: Time.current)
      risks = GrcRisk.open.includes(
        :grc_risk_assessments,
        :grc_risk_acceptances
      ).to_a

      appetites = GrcRiskAppetite.where(
        status: "Approved"
      ).index_by(&:grc_risk_category_id)

      distribution = %w[Low Medium High Critical Unassessed].index_with(0)
      heatmap = Hash.new(0)
      above_tolerance = 0
      above_appetite = 0
      unconfigured = 0
      expired = 0

      risks.each do |risk|
        assessment = risk.grc_risk_assessments.max_by do |item|
          [ item.assessed_at, item.id ]
        end

        if assessment && risk.assessment_current?
          distribution[assessment.residual_level] += 1

          heatmap[
            [ assessment.residual_likelihood, assessment.residual_impact ]
          ] += 1

          appetite = appetites[risk.grc_risk_category_id]

          case appetite&.exposure(assessment.residual_score)
          when "AboveTolerance"
            above_tolerance += 1
          when "AboveAppetite"
            above_appetite += 1
          when nil
            unconfigured += 1
          end
        else
          distribution["Unassessed"] += 1
        end

        if risk.status == "Accepted" && !risk.acceptance_current?(now: now)
          expired += 1
        end
      end

      {
        open_risks: risks.size,
        closed_risks: GrcRisk.where(status: "Closed").count,
        above_tolerance: above_tolerance,
        above_appetite: above_appetite,
        appetite_unconfigured: unconfigured,
        overdue_reviews: risks.count {
          |risk| risk.next_review_at && risk.next_review_at < now
        },
        overdue_treatments: GrcRiskTreatment.outstanding.where(
          grc_risk_id: risks.map(&:id)
        ).where("due_at < ?", now).count,
        invalid_acceptances: expired,
        distribution: distribution,
        heatmap: heatmap
      }
    end
  end
end
