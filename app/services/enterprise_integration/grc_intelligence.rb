module EnterpriseIntegration
  class GrcIntelligence
    MODELS = %w[
      GrcRisk
      GrcRiskCategory
      GrcRiskAssessment
      GrcRiskTreatment
      GrcRiskAcceptance
      GrcRiskAppetite
      GrcRiskAuthority
      GrcRiskControl
      GrcRiskConfigurationItem
      GrcRiskBusinessService
      GrcRiskTicket
      GrcRiskChange
      GrcRiskEvent
      GrcControl
      GrcControlAssessment
      GrcControlTestPlan
      GrcControlTest
      GrcAssuranceReview
      GrcFinding
      GrcRemediationAction
      GrcAssuranceEvent
      CyberSecurityBaseline
      CyberComplianceRule
      CyberComplianceRun
      CyberComplianceResult
      CyberComplianceEvent
      CyberFinding
      CyberIncident
      CyberIncidentEvidence
      CyberIncidentLink
    ].freeze

    DISTRIBUTION_COLUMNS = %w[
      status state severity outcome result effectiveness
      risk_level residual_risk_level inherent_risk_level
      decision priority
    ].freeze

    RISK_RELATIONSHIPS = {
      assessments: [ "GrcRiskAssessment", :grc_risk ],
      treatments: [ "GrcRiskTreatment", :grc_risk ],
      acceptances: [ "GrcRiskAcceptance", :grc_risk ],
      controls: [ "GrcRiskControl", :grc_risk ],
      configuration_items: [ "GrcRiskConfigurationItem", :grc_risk ],
      business_services: [ "GrcRiskBusinessService", :grc_risk ],
      tickets: [ "GrcRiskTicket", :grc_risk ],
      changes: [ "GrcRiskChange", :grc_risk ]
    }.freeze

    LINK_CONTRACTS = {
      "GrcRiskControl" => {
        grc_risk: "GrcRisk",
        grc_control: "GrcControl"
      },
      "GrcRiskTicket" => {
        grc_risk: "GrcRisk",
        itsm_ticket: "ItsmTicket"
      },
      "GrcRiskChange" => {
        grc_risk: "GrcRisk",
        change_request: "ChangeRequest"
      },
      "GrcRiskConfigurationItem" => {
        grc_risk: "GrcRisk",
        cmdb_configuration_item: "CmdbConfigurationItem"
      },
      "GrcRiskBusinessService" => {
        grc_risk: "GrcRisk",
        cmdb_business_service: "CmdbBusinessService"
      },
      "GrcControlAssessment" => {
        grc_control: "GrcControl"
      },
      "GrcControlTestPlan" => {
        grc_control: "GrcControl"
      },
      "GrcControlTest" => {
        grc_control_test_plan: "GrcControlTestPlan"
      },
      "GrcAssuranceReview" => {
        grc_control_test: "GrcControlTest"
      },
      "GrcRemediationAction" => {
        grc_finding: "GrcFinding"
      },
      "CyberComplianceResult" => {
        cmdb_configuration_item: "CmdbConfigurationItem",
        cyber_compliance_run: "CyberComplianceRun",
        cyber_compliance_rule: "CyberComplianceRule"
      },
      "CyberIncidentEvidence" => {
        cyber_incident: "CyberIncident"
      }
    }.freeze

    SAMPLE_LIMIT = 50

    def self.call
      new.call
    end

    def self.verify_contract!
      MODELS.each do |name|
        raise "Missing GRC model table: #{name}" unless
          name.constantize.table_exists?
      end

      LINK_CONTRACTS.each do |name, associations|
        associations.each do |association, expected|
          reflection = name.constantize.reflect_on_association(association)

          unless reflection &&
                 reflection.macro == :belongs_to &&
                 reflection.class_name == expected
            raise "GRC association mismatch: #{name}.#{association}"
          end
        end
      end

      RISK_RELATIONSHIPS.each_value do |name, association|
        reflection = name.constantize.reflect_on_association(association)

        unless reflection &&
               reflection.macro == :belongs_to &&
               reflection.class_name == "GrcRisk"
          raise "Risk association mismatch: #{name}.#{association}"
        end
      end

      true
    end

    def call
      self.class.verify_contract!

      populations = MODELS.to_h do |name|
        [ name, name.constantize.count ]
      end

      distributions = MODELS.to_h do |name|
        model = name.constantize

        values = DISTRIBUTION_COLUMNS.filter_map do |column|
          next unless model.column_names.include?(column)

          [ column, model.group(column).count ]
        end.to_h

        [ name, values ]
      end

      risk_coverage = risk_relationship_coverage(
        populations.fetch("GrcRisk")
      )

      control_coverage = control_evidence_coverage(populations)
      cyber_coverage = cybersecurity_coverage(populations)

      reviews = management_reviews(
        risk_coverage: risk_coverage,
        control_coverage: control_coverage,
        cyber_coverage: cyber_coverage
      )

      {
        generated_at: Time.current.iso8601,
        policy_version: GrcEvidencePolicy::VERSION,
        populations: populations,
        distributions: distributions,
        risk_coverage: risk_coverage,
        control_coverage: control_coverage,
        cybersecurity_coverage: cyber_coverage,
        assurance_state: GrcEvidencePolicy.assurance_state(
          tests: populations.fetch("GrcControlTest"),
          reviews: covered_parents(
            GrcAssuranceReview, :grc_control_test
          )
        ),
        risk_samples: risk_samples,
        sample_limit: SAMPLE_LIMIT,
        risk_samples_truncated:
          populations.fetch("GrcRisk") > SAMPLE_LIMIT,
        management_attention: reviews,
        management_attention_categories: reviews.size,
        navigation: navigation,
        enterprise_risk_appetite_compliance: "NotDetermined",
        enterprise_control_effectiveness: "NotEstablished",
        enterprise_cyber_compliance: "NotCertified",
        automatic_risk_acceptance: false,
        automatic_control_certification: false,
        automatic_finding_closure: false,
        automatic_remediation: false,
        operational_mutation_authorised: false,
        read_only: true,
        qualifications: [
          "Registered assessments do not establish current residual risk.",
          "Risk-control mappings do not establish control effectiveness.",
          "Acceptance records do not establish current acceptance validity.",
          "Historical compliance results are not a current compliance certification.",
          "Missing relationships require applicability review before being classified as deficiencies.",
          "Risk samples are bounded and are not the complete risk register.",
          "Management review categories may overlap.",
          "No governance decisions or operational state transitions are automated."
        ]
      }
    end

    def covered_parents(model, association)
      reflection = model.reflect_on_association(association)

      raise "Missing association: #{model.name}.#{association}" unless
        reflection && reflection.macro == :belongs_to

      model.joins(association)
        .distinct
        .count(reflection.foreign_key)
    end

    def risk_relationship_coverage(total)
      RISK_RELATIONSHIPS.map do |key, (name, association)|
        model = name.constantize

        relation = model.joins(association)

        # Count only resolved endpoints for cross-module mappings.
        endpoints = LINK_CONTRACTS.fetch(name, {}).keys - [ association ]

        endpoints.each do |endpoint|
          relation = relation.joins(endpoint)
        end

        reflection = model.reflect_on_association(association)

        GrcEvidencePolicy.coverage(
          label: "Risks with registered #{key.to_s.humanize.downcase}",
          total: total,
          covered: relation.distinct.count(reflection.foreign_key)
        ).merge(key: key)
      end
    end

    def control_evidence_coverage(populations)
      controls = populations.fetch("GrcControl")

      tested_controls = GrcControlTest
        .joins(grc_control_test_plan: :grc_control)
        .distinct
        .count("grc_control_test_plans.grc_control_id")

      [
        GrcEvidencePolicy.coverage(
          label: "Controls with registered assessments",
          total: controls,
          covered: covered_parents(
            GrcControlAssessment, :grc_control
          )
        ).merge(key: :control_assessments),

        GrcEvidencePolicy.coverage(
          label: "Controls with registered test plans",
          total: controls,
          covered: covered_parents(
            GrcControlTestPlan, :grc_control
          )
        ).merge(key: :control_test_plans),

        GrcEvidencePolicy.coverage(
          label: "Controls with registered test evidence",
          total: controls,
          covered: tested_controls
        ).merge(key: :control_tests),

        GrcEvidencePolicy.coverage(
          label: "Control tests with registered assurance reviews",
          total: populations.fetch("GrcControlTest"),
          covered: covered_parents(
            GrcAssuranceReview, :grc_control_test
          )
        ).merge(key: :assurance_reviews),

        GrcEvidencePolicy.coverage(
          label: "Findings with registered remediation actions",
          total: populations.fetch("GrcFinding"),
          covered: covered_parents(
            GrcRemediationAction, :grc_finding
          )
        ).merge(key: :finding_remediation)
      ]
    end

    def cybersecurity_coverage(populations)
      [
        GrcEvidencePolicy.coverage(
          label: "Compliance results linked to configuration items",
          total: populations.fetch("CyberComplianceResult"),
          covered: CyberComplianceResult
            .joins(:cmdb_configuration_item).count
        ).merge(key: :compliance_ci_identity),

        GrcEvidencePolicy.coverage(
          label: "Compliance runs with registered results",
          total: populations.fetch("CyberComplianceRun"),
          covered: covered_parents(
            CyberComplianceResult, :cyber_compliance_run
          )
        ).merge(key: :compliance_run_results),

        GrcEvidencePolicy.coverage(
          label: "Compliance rules with registered results",
          total: populations.fetch("CyberComplianceRule"),
          covered: covered_parents(
            CyberComplianceResult, :cyber_compliance_rule
          )
        ).merge(key: :compliance_rule_results),

        GrcEvidencePolicy.coverage(
          label: "Cyber incidents with registered evidence",
          total: populations.fetch("CyberIncident"),
          covered: covered_parents(
            CyberIncidentEvidence, :cyber_incident
          )
        ).merge(key: :cyber_incident_evidence)
      ]
    end

    def management_reviews(risk_coverage:, control_coverage:, cyber_coverage:)
      # Absence of optional risk acceptance, ticket or change
      # relationships is not inherently a governance exception.
      risk_review_keys = %i[assessments controls]

      selected = risk_coverage.select do |item|
        risk_review_keys.include?(item[:key])
      end

      selected += control_coverage
      selected += cyber_coverage

      selected.filter_map do |metric|
        GrcEvidencePolicy.review(
          label: metric.fetch(:label),
          count: metric.fetch(:uncovered),
          rationale:
            "Registered evidence is absent for this population. " \
            "Review applicability, lifecycle and evidence validity."
        )
      end
    end

    def risk_samples
      risks = GrcRisk.reorder(id: :desc)
        .readonly.limit(SAMPLE_LIMIT).to_a

      ids = risks.map(&:id)

      links = RISK_RELATIONSHIPS.to_h do |key, (name, association)|
        model = name.constantize
        reflection = model.reflect_on_association(association)
        foreign_key = reflection.foreign_key

        relation = model.joins(association).where(foreign_key => ids)

        endpoints = LINK_CONTRACTS.fetch(name, {}).keys - [ association ]

        endpoints.each do |endpoint|
          relation = relation.joins(endpoint)
        end

        [ key, relation.group(foreign_key).count ]
      end

      risks.map do |risk|
        attributes = %w[
          risk_number risk_identifier title name status
          risk_level residual_risk_level inherent_risk_level
        ].filter_map do |column|
          next unless risk.has_attribute?(column)

          [ column, risk[column] ]
        end.to_h

        {
          id: risk.id,
          attributes: attributes,
          registered_relationships: links.transform_values do |counts|
            counts.fetch(risk.id, 0)
          end,
          owner_registered: risk.has_attribute?("owner_id") &&
            risk["owner_id"].present?,
          residual_risk_validity: "NotDetermined",
          acceptance_validity: "NotDetermined"
        }
      end
    end

    def navigation
      helpers = Rails.application.routes.url_helpers

      candidates = {
        enterprise_grc_path: "Enterprise GRC",
        enterprise_risks_path: "Risk Management",
        enterprise_controls_path: "Control Management",
        enterprise_grc_risks_path: "Risk Register",
        enterprise_grc_controls_path: "Control Register",
        enterprise_cybersecurity_path: "Cybersecurity",
        enterprise_cyber_compliance_path: "Cyber Compliance",
        enterprise_cyber_incidents_path: "Cyber Incidents",
        enterprise_itsm_path: "IT Service Management",
        enterprise_changes_path: "Change Management"
      }

      candidates.filter_map do |helper, label|
        next unless helpers.respond_to?(helper)

        begin
          path = helpers.public_send(helper)

          next unless path.start_with?("/") &&
                      !path.start_with?("//")

          { label: label, path: path }
        rescue ActionController::UrlGenerationError, ArgumentError
          nil
        end
      end.uniq { |item| item[:path] }
    end
  end
end
