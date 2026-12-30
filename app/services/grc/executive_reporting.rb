# frozen_string_literal: true

require "csv"
module Grc
  class ExecutiveReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(actor: actor, roles: roles, permission: :grc_read)
      @actor, @roles = actor, roles
    end

    def self.safe_cell(value)
      return value unless value.is_a?(String)
      value.match?(/\A[\p{Space}\p{Cc}\p{Cf}]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]/u) || value.match?(/\A[\t\r\n]/) ? "'#{value}" : value
    end

    def percentage(n, d)
      d.zero? ? nil : (100.0 * n / d).round(1)
    end

    def call(now: Time.current)
      risks = GrcRisk.order(:id).to_a
      controls = GrcControl.order(:id).to_a
      findings = GrcFinding.order(:id).to_a
      exceptions = []
      add = ->(domain, row, type, severity) { exceptions << { domain: domain, id: row[:id], reference: row[:reference], type: type, severity: severity, description: type } }
      open_findings = findings.reject { |f| f.status == "Closed" }
      plans = GrcControlTestPlan.approved.to_a.group_by(&:grc_control_id)
      available = {}
      control_rows = controls.map do |c|
        assessment = c.latest_assessment
        cp = plans.fetch(c.id, [])
        open_count = open_findings.count { |f| f.grc_control_id == c.id }
        available[c.id] = c.status == "Active" && c.design_ready? && c.next_review_at && c.next_review_at >= now && open_count.zero?
        latest = cp.map { |p| p.grc_control_tests.order(performed_at: :desc, id: :desc).first }
        effective = available[c.id] && cp.any? && cp.zip(latest).all? do |p, t|
          p.next_test_at && p.next_test_at >= now && t && t.result == "Effective" &&
            t.performed_at >= assessment.assessed_at && t.grc_assurance_review&.decision == "Approved"
        end
        last = latest.compact.max_by { |t| [ t.performed_at, t.id ] }
        row = { id: c.id, reference: c.control_number, name: c.name, owner: c.owner.username, status: c.status,
          assurance: effective ? "Current effective" : "Not demonstrated", latest_test: last&.result,
          latest_test_at: last&.performed_at, approved_test_plans: cp.size,
          assurance_overdue: cp.any? { |p| !p.next_test_at || p.next_test_at < now }, open_findings: open_count }
        add.call("Control", row, "Assurance coverage gap", "High") if c.status == "Active" && !effective
        add.call("Control", row, "Suspended control", "High") if c.status == "Suspended"
        add.call("Control", row, "Overdue test plan", "High") if row[:assurance_overdue]
        add.call("Control", row, "Pending independent review", "Medium") if latest.compact.any? { |t| !t.grc_assurance_review }
        row
      end
      inherent = (1..5).to_a.product((1..5).to_a).index_with(0)
      residual = inherent.dup
      appetites = GrcRiskAppetite.where(status: "Approved").index_by(&:grc_risk_category_id)
      mappings = GrcRiskControl.approved.to_a.group_by(&:grc_risk_id)
      risk_rows = risks.map do |r|
        a = r.latest_assessment
        current = r.assessment_current?
        appetite = appetites[r.grc_risk_category_id]
        open = r.status != "Closed"
        if current && open
          inherent[[ a.inherent_likelihood, a.inherent_impact ]] += 1
          residual[[ a.residual_likelihood, a.residual_impact ]] += 1
        end
        rm = mappings.fetch(r.id, [])
        row = { id: r.id, reference: r.risk_number, title: r.title, category: r.grc_risk_category.name,
          owner: r.owner.username, status: r.status, current_assessment: current,
          inherent_score: current ? a.inherent_score : nil, residual_score: current ? a.residual_score : nil,
          residual_level: current ? a.residual_level : nil, historical_residual_score: a&.residual_score,
          exposure: !appetite ? "NotApproved" : current ? appetite.exposure(a.residual_score) : "Unassessed",
          approved_mappings: rm.size, available_controls: rm.count { |m| available[m.grc_control_id] },
          review_overdue: !!(open && r.next_review_at && r.next_review_at < now),
          acceptance: r.status == "Accepted" ? (r.acceptance_current?(now: now) ? "Current" : "Invalid") : "NotAccepted" }
        if open
          add.call("Risk", row, "Assessment required", "High") unless current
          add.call("Risk", row, row[:exposure], "High") if %w[AboveAppetite AboveTolerance].include?(row[:exposure])
          add.call("Risk", row, "Appetite not configured", "High") unless appetite
          add.call("Risk", row, "No available approved control", "High") if row[:available_controls].zero?
          add.call("Risk", row, "Overdue review", "High") if row[:review_overdue]
          add.call("Risk", row, "Invalid risk acceptance", "High") if row[:acceptance] == "Invalid"
        end
        row
      end
      ageing = [ "0-30 days", "31-60 days", "61-90 days", "Over 90 days" ].index_with(0)
      finding_rows = findings.map do |f|
        age = [ (now.to_date-f.created_at.to_date).to_i, 0 ].max
        open = f.status != "Closed"
        ageing[age <= 30 ? "0-30 days" : age <= 60 ? "31-60 days" : age <= 90 ? "61-90 days" : "Over 90 days"] += 1 if open
        actions = GrcRemediationAction.outstanding.where(grc_finding_id: f.id)
        row = { id: f.id, reference: f.finding_number, title: f.title, control: f.grc_control.control_number,
          owner: f.owner.username, severity: f.severity, status: f.status, age_days: age, due_at: f.due_at,
          overdue: open && f.due_at < now, outstanding_actions: actions.count, overdue_actions: actions.where("due_at < ?", now).count }
        add.call("Finding", row, "Overdue finding", f.severity) if row[:overdue]
        add.call("Finding", row, "Overdue remediation", f.severity) if row[:overdue_actions] > 0
        add.call("Finding", row, "Critical open finding", "Critical") if open && f.severity == "Critical"
        row
      end
      rr = risk_rows.reject { |r| r[:status] == "Closed" }; ac = control_rows.select { |c| c[:status] == "Active" }
      trace = {}; linked = []
      { configuration_item: [ GrcRiskConfigurationItem, :cmdb_configuration_item_id ], business_service: [ GrcRiskBusinessService, :cmdb_business_service_id ], ticket: [ GrcRiskTicket, :itsm_ticket_id ], change: [ GrcRiskChange, :change_request_id ] }.each do |kind, (model, key)|
        trace["#{kind}_links".to_sym] = model.count
        trace["distinct_#{kind}s".to_sym] = model.distinct.count(key)
        linked.concat(model.distinct.pluck(:grc_risk_id))
      end
      trace[:risks_with_enterprise_links] = linked.uniq.size
      trace[:risks_without_enterprise_links] = risks.size-linked.uniq.size
      { generated_at: now, risk_summary: { total_risks: risks.size, open_risks: rr.size, closed_risks: risks.size-rr.size,
        unassessed_or_stale: rr.count { |r| !r[:current_assessment] }, above_appetite: rr.count { |r| r[:exposure] == "AboveAppetite" },
        above_tolerance: rr.count { |r| r[:exposure] == "AboveTolerance" }, appetite_unconfigured: rr.count { |r| r[:exposure] == "NotApproved" },
        overdue_reviews: rr.count { |r| r[:review_overdue] }, invalid_acceptances: rr.count { |r| r[:acceptance] == "Invalid" },
        uncovered_risks: rr.count { |r| r[:available_controls].zero? }, control_coverage_percentage: percentage(rr.count { |r| r[:available_controls]>0 }, rr.size) },
        control_summary: { total_controls: controls.size, active_controls: ac.size, suspended_controls: controls.count { |c| c.status == "Suspended" },
          active_without_approved_tests: ac.count { |c| c[:approved_test_plans].zero? }, active_with_current_effective_assurance: ac.count { |c| c[:assurance] == "Current effective" },
          effective_assurance_coverage_percentage: percentage(ac.count { |c| c[:assurance] == "Current effective" }, ac.size) },
        assurance_summary: AssuranceReporting.new(actor: @actor, roles: @roles).call(now: now),
        finding_summary: { total_findings: findings.size, open_findings: open_findings.size, closed_findings: findings.size-open_findings.size,
          overdue_findings: finding_rows.count { |f| f[:overdue] }, ageing: ageing, severity: open_findings.group_by(&:severity).transform_values(&:size) },
        inherent_heatmap: inherent, residual_heatmap: residual, risks: risk_rows, controls: control_rows, findings: finding_rows,
        traceability: trace, exceptions: exceptions.sort_by { |e| [ %w[Critical High Medium Low].index(e[:severity]) || 4, e[:reference], e[:type] ] } }
    end

    def csv
      report = call
      CSV.generate do |out|
        out << %w[Section Reference Metric Value]
        report.each do |section, data|
          if data.is_a?(Array)
            data.each { |row| row.each { |k, v| out << [ section, row[:reference], k, v ].map { |x| self.class.safe_cell(x) } } }
          elsif data.is_a?(Hash)
            data.each { |k, v| out << [ section, "", k.to_s, v.is_a?(Hash) ? v.to_json : v ].map { |x| self.class.safe_cell(x) } }
          else
            out << [ section, "", "value", data ]
          end
        end
      end
    end
  end
end
