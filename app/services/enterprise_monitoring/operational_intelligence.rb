module EnterpriseMonitoring
  class OperationalIntelligence
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def call(now: Time.current)
      freshness = EvidenceFreshness.new(now: now).call

      correlation = EnterpriseCorrelation.new(now: now).call

      services = ServiceHealth.new(
        freshness: freshness
      ).call

      groups = correlation.fetch(:correlation_groups)

      eligible_ids = groups.map do |group|
        group.fetch(:configuration_item_id)
      end

      cross_domain = CrossDomainIntelligence.new(
        configuration_item_ids: eligible_ids
      ).call.index_by do |record|
        record[:configuration_item_id]
      end

      escalation = groups.filter_map do |group|
        next unless group[:escalation_recommended]

        related = cross_domain.fetch(
          group[:configuration_item_id]
        )

        {
          configuration_item_id: group[:configuration_item_id],
          configuration_item_name:
            group[:configuration_item_name],
          alert_ids: group[:alert_ids],
          alert_count: group[:alert_count],
          severities: group[:severities],
          existing_itsm_ticket_ids:
            related[:existing_itsm_ticket_ids],
          open_cyber_findings:
            related[:open_cyber_findings],
          unverified_patch_exposures:
            related[:unverified_patch_exposures],
          linked_grc_risk_ids:
            related[:linked_grc_risk_ids],
          disposition:
            related[:existing_itsm_ticket_ids].any? ?
              "ReviewExistingTickets" :
              "IncidentReviewRequired"
        }
      end

      {
        generated_at: now,
        evidence_freshness: freshness,
        alert_correlation: correlation,
        business_service_health: services,
        cross_domain_context: cross_domain.values,
        escalation_candidates: escalation,
        automatic_incident_creation: false,
        confirmed_root_cause: false
      }
    end
  end
end
