module EnterpriseIntegration
  class OperationalContext
    MAX_LINKS = 100

    CONTRACT = {
      EnterpriseMonitoringEvent: {
        enterprise_monitoring_target: "EnterpriseMonitoringTarget"
      },
      EnterpriseOperationalEvent: {
        enterprise_monitoring_target: "EnterpriseMonitoringTarget"
      },
      EnterpriseMonitoringTarget: {
        cmdb_configuration_item: "CmdbConfigurationItem"
      },
      CmdbConfigurationItem: {
        cmdb_business_services: "CmdbBusinessService",
        cmdb_source_references: "CmdbSourceReference"
      },
      EnterpriseEscalationRecord: {
        cmdb_configuration_item: "CmdbConfigurationItem",
        itsm_ticket: "ItsmTicket",
        enterprise_monitoring_alert: "EnterpriseMonitoringAlert"
      },
      ChangeRequest: {
        itsm_tickets: "ItsmTicket",
        cmdb_configuration_items: "CmdbConfigurationItem"
      }
    }.freeze

    def self.verify_contract!
      CONTRACT.each do |model_name, associations|
        model = model_name.to_s.constantize

        associations.each do |name, expected|
          reflection = model.reflect_on_association(name)

          unless reflection && reflection.class_name == expected
            raise ArgumentError,
                  "Integration contract mismatch: #{model_name}.#{name}"
          end
        end
      end

      true
    end

    def self.for_monitoring_event(id)
      new.from_event(
        EnterpriseMonitoringEvent.readonly.find(id)
      )
    end

    def self.for_operational_event(id)
      new.from_event(
        EnterpriseOperationalEvent.readonly.find(id)
      )
    end

    def self.for_configuration_item(id)
      new.from_configuration_item(
        CmdbConfigurationItem.readonly.find(id)
      )
    end

    def from_event(event)
      unless event.is_a?(EnterpriseMonitoringEvent) ||
             event.is_a?(EnterpriseOperationalEvent)
        raise ArgumentError, "Unsupported event type"
      end

      target = event.enterprise_monitoring_target
      ci = target&.cmdb_configuration_item

      result = build_context(ci)

      result.merge(
        source: reference(event),
        monitoring_target: reference(target),
        configuration_item_resolution:
          ci ? "Resolved" : "Unresolved",
        event_incident_correlation: "NotEstablished",
        gaps: result.fetch(:gaps) +
          (target ? [] : [ "Monitoring target unavailable" ])
      )
    end

    def from_configuration_item(ci)
      unless ci.is_a?(CmdbConfigurationItem)
        raise ArgumentError, "Unsupported configuration item"
      end

      build_context(ci).merge(
        source: reference(ci),
        configuration_item_resolution: "Resolved"
      )
    end

    private

    def build_context(ci)
      result = {
        configuration_item: reference(ci),
        business_services: [],
        escalation_records: [],
        related_tickets: [],
        related_changes: [],
        source_references: [],
        gaps: [],
        truncated_collections: [],
        relationship_scope: "Direct",
        impact_assessment: "NotAssessed",
        read_only: true
      }

      unless ci
        result[:gaps] << "Configuration item unavailable"
        return result
      end

      services = bounded(
        ci.cmdb_business_services,
        result,
        :business_services
      )

      escalations = bounded(
        EnterpriseEscalationRecord.where(
          cmdb_configuration_item_id: ci.id
        ),
        result,
        :escalation_records
      )

      sources = bounded(
        ci.cmdb_source_references,
        result,
        :source_references
      )

      tickets = escalations.filter_map(&:itsm_ticket)
                           .uniq(&:id)

      changes = if tickets.empty?
        []
      else
        bounded(
          ChangeRequest.joins(:itsm_tickets)
                       .where(
                         itsm_tickets: {
                           id: tickets.map(&:id)
                         }
                       ),
          result,
          :related_changes
        )
      end

      result[:business_services] =
        services.map { |record| reference(record) }

      result[:escalation_records] =
        escalations.map { |record| reference(record) }

      result[:related_tickets] =
        tickets.map { |record| reference(record) }

      result[:related_changes] =
        changes.map { |record| reference(record) }

      result[:source_references] =
        sources.map { |record| reference(record) }

      if services.empty?
        result[:gaps] << "No direct business service relationship"
      end

      if sources.empty?
        result[:gaps] << "No registered source reference"
      end

      result
    end

    def bounded(relation, result, key)
      records = relation.reorder(:id)
                        .distinct
                        .readonly
                        .limit(MAX_LINKS + 1)
                        .to_a

      if records.length > MAX_LINKS
        result[:truncated_collections] << key.to_s
      end

      records.first(MAX_LINKS)
    end

    def reference(record)
      return nil unless record

      {
        type: record.class.name,
        id: record.id
      }
    end
  end
end
