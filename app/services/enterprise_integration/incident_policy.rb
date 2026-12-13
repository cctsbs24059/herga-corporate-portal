# frozen_string_literal: true

module EnterpriseIntegration
  class IncidentPolicy
    VERSION = "1.0-preview"

    FAILURE_SEVERITIES = %w[
      critical fatal error
    ].freeze

    NON_FAILURE_SEVERITIES = %w[
      informational info debug notice
    ].freeze

    RECOVERY_STATES = %w[
      recovered resolved cleared closed
    ].freeze

    def self.call(
      source_kind:,
      severity: nil,
      state: nil,
      configuration_item_id: nil,
      candidate_ticket_ids: [],
      existing_escalation_ticket_ids: []
    )
      severity = severity.to_s.strip.downcase
      state = state.to_s.strip.downcase

      candidates = (
        candidate_ticket_ids +
        existing_escalation_ticket_ids
      ).compact.uniq.sort

      decision, reason = if source_kind == "MonitoringGovernance"

        [
          "NotEligible",
          "Administrative monitoring evidence is not an incident."
        ]

      elsif !%w[OperationalEvent MonitoringAlert].include?(source_kind)

        [
          "ReviewRequired",
          "Unsupported evidence classification."
        ]

      elsif RECOVERY_STATES.include?(state)

        [
          "RecoveryReview",
          "Recovery evidence requires existing incident review."
        ]

      elsif NON_FAILURE_SEVERITIES.include?(severity)

        [
          "NotEligible",
          "Informational evidence does not establish a failure."
        ]

      elsif configuration_item_id.nil?

        [
          "IdentityReview",
          "Affected configuration item is not established."
        ]

      elsif !FAILURE_SEVERITIES.include?(severity)

        [
          "ReviewRequired",
          "Failure eligibility is not established."
        ]

      elsif candidates.any?

        [
          "CorrelationReview",
          "Existing related tickets require duplicate review."
        ]

      else

        [
          "IncidentProposalReview",
          "Potential failure requires authorised incident assessment."
        ]

      end

      {
        policy_version: VERSION,
        decision: decision,
        reason: reason,
        candidate_ticket_ids: candidates,
        automatic_creation_authorised: false,
        automatic_correlation_authorised: false,
        operational_mutation_authorised: false,
        read_only: true
      }
    end
  end
end
