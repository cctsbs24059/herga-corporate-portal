require "set"
require "csv"

module Cybersecurity
  class ExecutiveReporting
    CLOSED_INCIDENT = "Closed".freeze
    VERIFIED_PATCH = "Verified".freeze

    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )

      @actor = actor
      @roles = roles
    end

    def call(now: Time.current)
      ApplicationRecord.transaction(
        isolation: :repeatable_read
      ) do
        build_report(now)
      end
    end

    def csv(now: Time.current)
      report = call(now: now)

      CSV.generate(force_quotes: true) do |output|
        output << %w[Domain Indicator Value]

        %i[
          vulnerabilities
          assessments
          compliance
          incidents
          patches
          enterprise
          grc
          ageing
          correlation
        ].each do |section|
          report.fetch(section).each do |key, value|
            next if value.is_a?(Hash) || value.is_a?(Array)

            output << [
              safe_cell(section.to_s.humanize),
              safe_cell(key.to_s.humanize),
              safe_cell(value.nil? ? "N/A" : value)
            ]
          end
        end

        output << [
          "Report",
          "Generated at",
          report.fetch(:generated_at).iso8601
        ]

        output << [
          "Report",
          "Evidence interpretation",
          "Recorded evidence only; absence is not assurance"
        ]
      end
    end

    private

    def build_report(now)
      findings = CyberFinding.all
      open_findings = findings.where.not(status: "Closed")

      incidents = CyberIncident.all
      open_incidents = incidents.where.not(
        status: CLOSED_INCIDENT
      )

      exposures = CyberPatchExposure.all
      open_exposures = exposures.where.not(
        status: VERIFIED_PATCH
      )

      baseline_ids = CyberSecurityBaseline
        .where(status: "Approved")
        .pluck(:id)

      latest_runs = baseline_ids.filter_map do |baseline_id|
        CyberComplianceRun
          .where(cyber_security_baseline_id: baseline_id)
          .order(assessed_at: :desc, id: :desc)
          .pick(:id)
      end

      compliance_results = CyberComplianceResult.where(
        cyber_compliance_run_id: latest_runs
      )

      distribution = compliance_results.group(:status).count

      compliant = distribution.fetch("Compliant", 0)
      non_compliant = distribution.fetch("NonCompliant", 0)

      determinate = compliant + non_compliant

      latest_resolution_ids = CyberObservationResolution
        .group(:cyber_security_observation_id)
        .maximum(:id)
        .values

      resolutions = CyberObservationResolution.where(
        id: latest_resolution_ids
      )

      unresolved = resolutions.where(
        status: %w[Unmatched Ambiguous OutOfScope]
      )

      eligible_items = CmdbConfigurationItem.where.not(
        status: [
          "",
          "Retired",
          "Decommissioned",
          "Disposed",
          "Deleted",
          "Archived"
        ]
      ).where.not(status: nil)

      if CmdbConfigurationItem.column_names.include?("retired_at")
        eligible_items = eligible_items.where(retired_at: nil)
      end

      eligible_ids = eligible_items.pluck(:id).to_set

      vulnerability_ids = open_findings
        .distinct.pluck(:cmdb_configuration_item_id).compact

      patch_ids = open_exposures
        .distinct.pluck(:cmdb_configuration_item_id).compact

      deviation_ids = compliance_results
        .where(status: "NonCompliant")
        .distinct.pluck(:cmdb_configuration_item_id).compact

      affected_ids = (
        vulnerability_ids + patch_ids + deviation_ids
      ).to_set

      eligible_affected = affected_ids & eligible_ids

      assessment_ids = resolutions.where(
        status: %w[Matched Registered Existing Recurrence]
      ).distinct.pluck(:cmdb_configuration_item_id).compact

      configuration_ids = compliance_results.where(
        status: %w[Compliant NonCompliant]
      ).distinct.pluck(:cmdb_configuration_item_id).compact

      observed_ids = (
        assessment_ids + configuration_ids
      ).to_set & eligible_ids

      risk_links = CyberFindingLink.where(
        cyber_finding_id: open_findings.select(:id),
        target_type: "GrcRisk"
      )

      valid_risk_links = risk_links.where(
        target_id: GrcRisk.select(:id)
      )

      linked_finding_count = valid_risk_links
        .distinct.count(:cyber_finding_id)

      business_services = business_service_exposure(
        eligible_affected.to_a
      )

      {
        generated_at: now,

        vulnerabilities: {
          catalogue_entries: CyberVulnerability.count,
          total_findings: findings.count,
          open_findings: open_findings.count,
          critical_open: open_findings.where(
            priority: "Critical"
          ).count,
          high_open: open_findings.where(
            priority: "High"
          ).count,
          overdue: open_findings.where(
            "due_at < ?", now
          ).count,
          pending_retest: findings.where(
            status: "PendingRetest"
          ).count,
          recurring_findings: findings.where(
            "recurrence_count > 0"
          ).count,
          closed_findings: findings.where(
            status: "Closed"
          ).count
        },

        assessments: {
          registered_scanners: CyberScanner.count,
          active_scanners: CyberScanner.where(active: true).count,
          assessment_runs: CyberAssessmentRun.count,
          partial_assessments: CyberAssessmentRun.where(
            status: "Partial"
          ).count,
          observations: CyberSecurityObservation.count,
          unresolved_observations: unresolved.count,
          observations_without_resolution:
            CyberSecurityObservation.count -
            latest_resolution_ids.size
        },

        compliance: {
          approved_baselines: baseline_ids.size,
          assessed_baselines: latest_runs.size,
          unassessed_baselines:
            baseline_ids.size - latest_runs.size,
          latest_results: compliance_results.count,
          compliant: compliant,
          non_compliant: non_compliant,
          insufficient_evidence:
            distribution.fetch("InsufficientEvidence", 0),
          not_applicable:
            distribution.fetch("NotApplicable", 0),
          errors: distribution.fetch("Error", 0),
          determinate_results: determinate,
          compliance_percentage:
            percentage(compliant, determinate)
        },

        incidents: {
          total_incidents: incidents.count,
          open_incidents: open_incidents.count,
          closed_incidents: incidents.where(
            status: CLOSED_INCIDENT
          ).count,
          status_distribution: incidents.group(:status).count
        },

        patches: {
          catalogue_entries: CyberPatch.count,
          total_exposures: exposures.count,
          open_exposures: open_exposures.count,
          scheduled_exposures: exposures.where(
            status: "Scheduled"
          ).count,
          deployed_exposures: exposures.where(
            status: "Deployed"
          ).count,
          verified_exposures: exposures.where(
            status: VERIFIED_PATCH
          ).count,
          approved_campaigns: CyberPatchCampaign.where(
            status: "Approved"
          ).count,
          closed_campaigns: CyberPatchCampaign.where(
            status: "Closed"
          ).count
        },

        enterprise: {
          configuration_items: CmdbConfigurationItem.count,
          eligible_configuration_items: eligible_ids.size,
          affected_configuration_items: affected_ids.size,
          affected_eligible_items: eligible_affected.size,
          affected_ineligible_or_missing_items:
            (affected_ids - eligible_ids).size,
          vulnerability_affected_items:
            vulnerability_ids.size,
          patch_affected_items: patch_ids.size,
          compliance_affected_items: deviation_ids.size,
          items_with_recorded_assessment_evidence:
            observed_ids.size,
          items_without_recorded_assessment_evidence:
            eligible_ids.size - observed_ids.size,
          recorded_evidence_coverage_percentage:
            percentage(observed_ids.size, eligible_ids.size),
          infrastructure_assets: InfrastructureAsset.count,
          configuration_resources:
            InfrastructureConfigurationResource.count,
          business_services: CmdbBusinessService.count,
          directly_affected_business_services:
            business_services.fetch(:count),
          business_service_correlation_available:
            business_services.fetch(:available)
        },

        grc: {
          registered_risks: GrcRisk.count,
          open_findings_with_direct_risk_link:
            linked_finding_count,
          open_findings_without_direct_risk_link:
            open_findings.count - linked_finding_count,
          directly_linked_risks:
            valid_risk_links.distinct.count(:target_id),
          orphaned_risk_links:
            risk_links.count - valid_risk_links.count
        },

        ageing: {
          open_0_to_30_days: open_findings.where(
            "identified_at >= ?", now - 30.days
          ).count,
          open_31_to_60_days: open_findings.where(
            identified_at: (now - 60.days)...(now - 30.days)
          ).count,
          open_61_to_90_days: open_findings.where(
            identified_at: (now - 90.days)...(now - 60.days)
          ).count,
          open_over_90_days: open_findings.where(
            "identified_at < ?", now - 90.days
          ).count,
          overdue_findings: open_findings.where(
            "due_at < ?", now
          ).count
        },

        correlation: EnterpriseCorrelation.new(
          actor: @actor,
          roles: @roles
        ).call(now: now),

        affected_items: affected_item_details(
          eligible_affected.to_a,
          open_findings,
          open_exposures,
          compliance_results
        )
      }
    end

    def percentage(numerator, denominator)
      return nil if denominator.zero?

      (100.0 * numerator / denominator).round(2)
    end

    def business_service_exposure(configuration_item_ids)
      columns = CmdbServiceDependency.column_names

      required = %w[
        cmdb_business_service_id
        cmdb_configuration_item_id
      ]

      unless (required - columns).empty?
        return { available: false, count: nil }
      end

      dependencies = CmdbServiceDependency.where(
        cmdb_configuration_item_id: configuration_item_ids,
        cmdb_business_service_id: CmdbBusinessService
          .where(status: "Active").select(:id),
        status: "Active"
      )

      {
        available: true,
        count: dependencies.distinct.count(
          :cmdb_business_service_id
        )
      }
    end

    def affected_item_details(
      ids,
      findings,
      exposures,
      compliance_results
    )
      vulnerability_counts = findings.where(
        cmdb_configuration_item_id: ids
      ).group(:cmdb_configuration_item_id).count

      patch_counts = exposures.where(
        cmdb_configuration_item_id: ids
      ).group(:cmdb_configuration_item_id).count

      deviation_counts = compliance_results.where(
        cmdb_configuration_item_id: ids,
        status: "NonCompliant"
      ).group(:cmdb_configuration_item_id).count

      ids.map do |id|
        {
          configuration_item_id: id,
          open_findings: vulnerability_counts.fetch(id, 0),
          open_patch_exposures: patch_counts.fetch(id, 0),
          configuration_deviations: deviation_counts.fetch(id, 0)
        }
      end.sort_by do |row|
        [
          -row.fetch(:open_findings),
          -row.fetch(:open_patch_exposures),
          -row.fetch(:configuration_deviations),
          row.fetch(:configuration_item_id)
        ]
      end.first(100)
    end

    def safe_cell(value)
      return value if value.is_a?(Numeric)

      text = value.to_s

      if text.match?(
        /\A[\s\uFEFF]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]/
      ) || text.match?(/\A[\t\r\n]/)
        "'#{text}"
      else
        text
      end
    end
  end
end
