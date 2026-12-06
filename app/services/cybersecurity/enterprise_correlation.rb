require "set"

module Cybersecurity
  class EnterpriseCorrelation
    INACTIVE_STATES = %w[
      inactive retired decommissioned disposed
      deleted archived disabled revoked removed
    ].freeze

    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )
    end

    def call(now: Time.current)
      findings = CyberFinding.where.not(status: "Closed")
      patches = CyberPatchExposure.where.not(status: "Verified")
      incidents = CyberIncident.where.not(status: "Closed")

      eligible = CmdbConfigurationItem.where.not(status: nil)
        .where.not(status: "")

      eligible = eligible.where.not(
        "LOWER(status) IN (?)", INACTIVE_STATES
      )

      if CmdbConfigurationItem.column_names.include?("retired_at")
        eligible = eligible.where(retired_at: nil)
      end

      eligible_ids = eligible.pluck(:id).to_set

      finding_ids = findings.pluck(
        :cmdb_configuration_item_id
      ).compact.to_set

      patch_ids = patches.pluck(
        :cmdb_configuration_item_id
      ).compact.to_set

      incident_ids = incident_configuration_items(incidents)

      compliance_ids = current_compliance_deviations

      affected_ids = (
        finding_ids | patch_ids |
        incident_ids | compliance_ids
      ) & eligible_ids

      dependencies = CmdbServiceDependency
        .where(cmdb_configuration_item_id: affected_ids.to_a)
        .where(status: "Active")

      services = CmdbBusinessService.where(
        id: dependencies.select(:cmdb_business_service_id),
        status: "Active"
      )

      service_ids = services.pluck(:id)

      dependency_groups = dependencies.where(
        cmdb_business_service_id: service_ids
      ).group_by(&:cmdb_business_service_id)

      service_details = services.order(:name, :id).map do |service|
        ids = dependency_groups.fetch(service.id, [])
          .map(&:cmdb_configuration_item_id).to_set

        {
          id: service.id,
          name: service.name,
          criticality: service.criticality,
          affected_items: ids.size,
          vulnerability_items: (ids & finding_ids).size,
          patch_items: (ids & patch_ids).size,
          incident_items: (ids & incident_ids).size,
          compliance_items: (ids & compliance_ids).size
        }
      end

      direct_links = CyberFindingLink.where(
        cyber_finding_id: findings.select(:id),
        target_type: "GrcRisk",
        target_id: GrcRisk.select(:id)
      )

      direct_risk_ids = direct_links.distinct.pluck(:target_id)

      indirect_ci_risks = GrcRiskConfigurationItem.where(
        cmdb_configuration_item_id: affected_ids.to_a,
        grc_risk_id: GrcRisk.select(:id)
      ).distinct.pluck(:grc_risk_id)

      indirect_service_risks = GrcRiskBusinessService.where(
        cmdb_business_service_id: service_ids,
        grc_risk_id: GrcRisk.select(:id)
      ).distinct.pluck(:grc_risk_id)

      all_risk_ids = (
        direct_risk_ids +
        indirect_ci_risks +
        indirect_service_risks
      ).uniq

      exceptions = CyberRiskException.where(
        cyber_finding_id: findings.select(:id),
        revoked_at: nil
      ).where("expires_at > ?", now)
       .where("approved_at <= ?", now)

      closed = CyberFinding.where(status: "Closed")

      verified_closed = closed.where(
        id: CyberVerification.where(
          result: "Passed"
        ).select(:cyber_finding_id)
      )

      {
        generated_at: now,
        affected_configuration_items: affected_ids.size,
        incident_affected_items:
          (incident_ids & eligible_ids).size,
        active_affected_business_services: services.count,
        direct_risk_count: direct_risk_ids.size,
        indirect_ci_risk_count: indirect_ci_risks.size,
        indirect_service_risk_count:
          indirect_service_risks.size,
        distinct_correlated_risks: all_risk_ids.size,
        current_vulnerability_exceptions: exceptions.count,
        findings_with_current_exception:
          exceptions.distinct.count(:cyber_finding_id),
        closed_findings: closed.count,
        closed_findings_with_passed_verification:
          verified_closed.count,
        closed_findings_without_passed_verification:
          closed.count - verified_closed.count,
        service_details: service_details
      }
    end

    private

    def incident_configuration_items(incidents)
      required = %w[
        cyber_incident_id target_type target_id
      ]

      unless (required - CyberIncidentLink.column_names).empty?
        raise "Unsupported incident link contract"
      end

      CyberIncidentLink.where(
        cyber_incident_id: incidents.select(:id),
        target_type: "CmdbConfigurationItem"
      ).distinct.pluck(:target_id).to_set
    end

    def current_compliance_deviations
      baseline_ids = CyberSecurityBaseline.where(
        status: "Approved"
      ).pluck(:id)

      run_ids = baseline_ids.filter_map do |id|
        CyberComplianceRun.where(
          cyber_security_baseline_id: id
        ).order(
          assessed_at: :desc,
          id: :desc
        ).pick(:id)
      end

      CyberComplianceResult.where(
        cyber_compliance_run_id: run_ids,
        status: "NonCompliant"
      ).distinct.pluck(
        :cmdb_configuration_item_id
      ).compact.to_set
    end
  end
end
