module Cybersecurity
  class AssessmentReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )
    end

    def call
      latest = CyberObservationResolution.where(
        id: CyberObservationResolution
          .select("MAX(id)")
          .group(:cyber_security_observation_id)
      )

      {
        scanners: CyberScanner.count,
        active_scanners: CyberScanner.active.count,
        authorised_targets: CyberScanTarget.active.count,
        assessment_runs: CyberAssessmentRun.count,
        partial_assessments:
          CyberAssessmentRun.where(status: "Partial").count,
        observations: CyberSecurityObservation.count,
        matched: latest.where(status: "Matched").count,
        quarantined: latest.where(
          status: %w[Unmatched Ambiguous OutOfScope]
        ).count,
        registered: latest.where(status: "Registered").count,
        existing: latest.where(status: "Existing").count,
        recurrence: latest.where(status: "Recurrence").count
      }
    end
  end
end
