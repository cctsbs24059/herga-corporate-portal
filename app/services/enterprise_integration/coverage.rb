module EnterpriseIntegration
  class Coverage
    def self.call
      new.call
    end

    def call
      OperationalContext.verify_contract!

      targets = EnterpriseMonitoringTarget.all
      monitoring_events = EnterpriseMonitoringEvent.all
      operational_events = EnterpriseOperationalEvent.all
      configuration_items = CmdbConfigurationItem.all
      escalations = EnterpriseEscalationRecord.all

      {
        generated_at: Time.current.utc.iso8601,
        read_only: true,
        monitoring_target_identity: metric(
          targets.count,
          targets.joins(:cmdb_configuration_item).count
        ),
        monitoring_event_identity: metric(
          monitoring_events.count,
          monitoring_events.joins(
            enterprise_monitoring_target: :cmdb_configuration_item
          ).count
        ),
        operational_event_identity: metric(
          operational_events.count,
          operational_events.joins(
            enterprise_monitoring_target: :cmdb_configuration_item
          ).count
        ),
        configuration_item_source_coverage: metric(
          configuration_items.count,
          configuration_items.joins(:cmdb_source_references)
                             .distinct.count
        ),
        business_service_relationship_coverage: metric(
          configuration_items.count,
          configuration_items.joins(:cmdb_business_services)
                             .distinct.count
        ),
        escalation_ticket_coverage: metric(
          escalations.count,
          escalations.joins(:itsm_ticket).count
        ),
        change_ticket_relationships: {
          change_requests: ChangeRequest.count,
          linked_change_requests:
            ChangeRequest.joins(:itsm_tickets).distinct.count
        },
        qualifications: [
          "Relationships do not establish service impact.",
          "CI-level ticket context does not establish event causation.",
          "Source references require source-specific identity verification.",
          "GRC correlation is not implemented in this foundation.",
          "Coverage includes historical and inactive records."
        ]
      }
    end

    private

    def metric(total, resolved)
      unless resolved.between?(0, total)
        raise ArgumentError, "Invalid integration population"
      end

      {
        total: total,
        resolved: resolved,
        unresolved: total - resolved,
        coverage_percentage:
          total.zero? ? nil : (resolved * 100.0 / total).round(2)
      }
    end
  end
end
