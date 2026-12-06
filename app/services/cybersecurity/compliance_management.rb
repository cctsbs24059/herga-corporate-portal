module Cybersecurity
  class ComplianceManagement
    class WorkflowConflict < StandardError; end

    MAX_RESULTS = 20_000

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register_baseline!(code:, name:, description:)
      authorize!(:approve)

      transaction do
        code = code.to_s.strip.upcase

        version = CyberSecurityBaseline
          .where(code: code).maximum(:version).to_i + 1

        baseline = CyberSecurityBaseline.create!(
          code: code,
          name: name,
          description: description,
          version: version,
          registered_by: @actor
        )

        event!(baseline, "BaselineRegistered",
          "Security baseline draft registered")

        baseline
      end
    end

    def add_rule!(baseline_id:, code:, title:, resource_type:,
                  property_path:, operator:, expected_value:,
                  severity:, remediation_guidance:,
                  maximum_age_days: 30)
      authorize!(:approve)

      transaction do
        baseline = CyberSecurityBaseline.lock.find(baseline_id)

        rule = baseline.cyber_compliance_rules.create!(
          code: code.to_s.strip.upcase,
          title: title,
          resource_type: resource_type,
          property_path: property_path,
          operator: operator,
          expected_value: expected_value,
          severity: severity,
          remediation_guidance: remediation_guidance,
          maximum_age_days: maximum_age_days
        )

        event!(baseline, "RuleRegistered",
          "Compliance rule #{rule.code} registered")

        rule
      end
    end

    def approve!(baseline_id:, rationale:)
      authorize!(:approve)

      transaction do
        baseline = CyberSecurityBaseline.lock.find(baseline_id)

        conflict!("Baseline must be Draft") unless
          baseline.status == "Draft"

        conflict!("Independent approver required") if
          baseline.registered_by_id == @actor.id

        conflict!("Baseline has no rules") unless
          baseline.cyber_compliance_rules.exists?

        CyberSecurityBaseline.approved
          .where(code: baseline.code).lock.each do |old|

          old.update!(status: "Retired")

          event!(old, "BaselineRetired",
            "Superseded by baseline version #{baseline.version}")
        end

        baseline.update!(
          status: "Approved",
          approved_by: @actor,
          approved_at: Time.current,
          approval_rationale: rationale
        )

        event!(baseline, "BaselineApproved", rationale)

        baseline
      end
    end

    def assess!(baseline_id:)
      authorize!(:manage)

      transaction do
        baseline = CyberSecurityBaseline.lock.find(baseline_id)

        conflict!("Approved baseline required") unless
          baseline.status == "Approved"

        rules = baseline.cyber_compliance_rules.order(:id).to_a

        now = Time.current

        total = rules.sum do |rule|
          InfrastructureConfigurationResource
            .where(resource_type: rule.resource_type).count
        end

        conflict!("Assessment exceeds result limit") if
          total > MAX_RESULTS

        run = CyberComplianceRun.create!(
          cyber_security_baseline: baseline,
          assessed_by: @actor,
          assessed_at: now,
          result_count: total
        )

        rules.each do |rule|
          InfrastructureConfigurationResource
            .where(resource_type: rule.resource_type)
            .find_each do |resource|

            outcome = evaluate(rule, resource, now)

            run.cyber_compliance_results.create!(
              cyber_compliance_rule: rule,
              infrastructure_configuration_resource: resource,
              infrastructure_configuration_run_id:
                resource.last_discovery_run_id,
              cmdb_configuration_item: outcome[:ci],
              status: outcome.fetch(:status),
              rationale: outcome.fetch(:rationale),
              observed_at: resource.last_observed_at,
              evidence: outcome.fetch(:evidence)
            )
          end
        end

        conflict!("Assessment population changed") unless
          run.cyber_compliance_results.count == total

        event!(baseline, "AssessmentCompleted",
          "Assessment #{run.id}: #{total} results")

        run
      end
    end

    def register_finding!(result_id:, owner_id:, due_at:)
      authorize!(:manage)

      transaction do
        result = CyberComplianceResult.lock.find(result_id)
        baseline = result.cyber_compliance_run.cyber_security_baseline
        rule = result.cyber_compliance_rule

        existing_event = result.cyber_compliance_events.find_by(
          action: "FindingRegistered"
        )

        next existing_event.cyber_finding if existing_event

        conflict!("Non-compliant result required") unless
          result.status == "NonCompliant"

        conflict!("Current approved baseline required") unless
          baseline.status == "Approved"

        resource = result.infrastructure_configuration_resource
        current = evaluate(rule, resource, Time.current)

        ci = current[:ci]

        conflict!("Current evidence or identity no longer matches") unless
          current[:status] == "NonCompliant" &&
          ci.present? &&
          ci.id == result.cmdb_configuration_item_id &&
          resource.last_observed_at == result.observed_at &&
          current[:evidence] == result.evidence

        management = VulnerabilityManagement.new(
          actor: @actor, roles: @roles
        )

        reference = "CFG-#{rule.id}"

        vulnerability = CyberVulnerability.find_by(
          reference: reference
        )

        vulnerability ||= management.register_vulnerability!(
          reference: reference,
          title: rule.title,
          description: "Approved security configuration deviation",
          remediation_guidance: rule.remediation_guidance,
          severity: rule.severity
        )

        finding = CyberFinding.find_by(
          cyber_vulnerability: vulnerability,
          cmdb_configuration_item: ci
        )

        if finding&.status == "Closed"
          conflict!("Closed finding requires governed recurrence review")
        end

        finding ||= management.register_finding!(
          vulnerability_id: vulnerability.id,
          configuration_item_id: ci.id,
          owner_id: owner_id,
          priority: rule.severity,
          evidence: "Compliance result #{result.id}: #{result.rationale}",
          due_at: due_at
        )

        event!(baseline, "FindingRegistered",
          "Compliance result linked to vulnerability finding",
          result: result, finding: finding)

        finding
      end
    end

    def evaluate(rule, resource, now = Time.current)
      ci = mapped_ci(resource)

      evidence = {
        "resource_id" => resource.id,
        "resource_type" => resource.resource_type,
        "property_path" => rule.property_path,
        "expected_value" => rule.expected_value,
        "operator" => rule.operator,
        "discovery_run_id" => resource.last_discovery_run_id
      }

      outcome = lambda do |status, rationale|
        {
          ci: ci,
          status: status,
          rationale: rationale,
          evidence: evidence
        }
      end

      unless resource.resource_type == rule.resource_type
        return outcome.call("NotApplicable",
          "Resource type does not match rule")
      end

      unless ci
        return outcome.call("InsufficientEvidence",
          "No eligible active CMDB source mapping")
      end

      if resource.last_observed_at.blank? ||
         resource.last_observed_at > now ||
         resource.last_observed_at < now - rule.maximum_age_days.days
        return outcome.call("InsufficientEvidence",
          "Configuration evidence is stale or invalid")
      end

      value = resource.properties

      rule.property_path.split(".").each do |key|
        unless value.is_a?(Hash) && value.key?(key)
          return outcome.call("InsufficientEvidence",
            "Required configuration property is unavailable")
        end

        value = value[key]
      end

      unless compatible_value_types?(value, rule.expected_value)
        return outcome.call("InsufficientEvidence",
          "Observed property has an incompatible data type")
      end

      evidence["observed_value"] = value

      equal = value == rule.expected_value

      passed = case rule.operator
      when "Equals" then equal
      when "NotEquals" then !equal
      else
        return outcome.call("Error", "Unsupported operator")
      end

      outcome.call(
        passed ? "Compliant" : "NonCompliant",
        passed ?
          "Observed configuration satisfies approved rule" :
          "Observed configuration deviates from approved rule"
      )
    end

    private

    def compatible_value_types?(observed, expected)
      return false if observed.nil? || expected.nil?

      observed_boolean =
        observed.equal?(true) || observed.equal?(false)

      expected_boolean =
        expected.equal?(true) || expected.equal?(false)

      if observed_boolean || expected_boolean
        return observed_boolean && expected_boolean
      end

      observed.class == expected.class
    end

    def mapped_ci(resource)
      references = CmdbSourceReference.where(
        source_system: "EnterpriseConfiguration",
        source_record_type: "InfrastructureConfigurationResource",
        source_record_id: resource.id,
        status: "Active"
      ).includes(:cmdb_configuration_item).limit(2).to_a

      return nil unless references.size == 1

      ci = references.first.cmdb_configuration_item
      return nil unless ci
      return nil if ci.status.blank?
      return nil if %w[
        Retired Decommissioned Disposed Deleted Archived
      ].include?(ci.status)

      if ci.respond_to?(:retired_at) && ci.retired_at.present?
        return nil
      end

      ci
    end

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def transaction
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(" \
          "#{VulnerabilityManagement::LOCK_KEY})"
        )

        yield
      end
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def event!(baseline, action, rationale, result: nil, finding: nil)
      CyberComplianceEvent.create!(
        cyber_security_baseline: baseline,
        cyber_compliance_result: result,
        cyber_finding: finding,
        actor: @actor,
        action: action,
        rationale: rationale,
        occurred_at: Time.current
      )
    end
  end
end
