module EnterpriseMonitoring
  class CrossDomainIntelligence
    def initialize(configuration_item_ids:)
      @ids = Array(configuration_item_ids).map do |id|
        Integer(id)
      end.uniq
    end

    def call
      findings = CyberFinding
        .where(cmdb_configuration_item_id: @ids)
        .where.not(status: "Closed")

      patches = CyberPatchExposure
        .where(cmdb_configuration_item_id: @ids)
        .where.not(status: "Verified")

      ticket_links = ItsmTicketCi
        .where(cmdb_configuration_item_id: @ids)

      risks = GrcRiskConfigurationItem
        .where(cmdb_configuration_item_id: @ids)

      @ids.map do |ci_id|
        {
          configuration_item_id: ci_id,
          open_cyber_findings:
            findings.where(cmdb_configuration_item_id: ci_id).count,
          unverified_patch_exposures:
            patches.where(cmdb_configuration_item_id: ci_id).count,
          existing_itsm_ticket_ids:
            ticket_links
              .where(cmdb_configuration_item_id: ci_id)
              .distinct
              .pluck(:itsm_ticket_id),
          linked_grc_risk_ids:
            risks
              .where(cmdb_configuration_item_id: ci_id)
              .distinct
              .pluck(:grc_risk_id)
        }
      end
    end
  end
end
