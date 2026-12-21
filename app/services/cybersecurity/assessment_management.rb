require "json"
require "digest"
require "time"
require "bigdecimal"

module Cybersecurity
  class AssessmentManagement
    class ImportError < StandardError; end

    MAX_BYTES = 10.megabytes
    MAX_OBSERVATIONS = 5_000

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register_scanner!(code:, name:, provider:, description:)
      authorize!(:approve)

      transaction do
        scanner = CyberScanner.create!(
          code: code,
          name: name,
          provider: provider,
          description: description,
          registered_by: @actor,
          active: false
        )

        event!(scanner, "ScannerRegistered",
               "Assessment source registered")

        scanner
      end
    end

    def activate!(scanner_id:, active:, rationale:)
      authorize!(:approve)

      unless [ true, false ].include?(active)
        raise ImportError, "Invalid activation state"
      end

      transaction do
        scanner = CyberScanner.lock.find(scanner_id)

        if active && scanner.registered_by_id == @actor.id
          raise ImportError, "Independent scanner approver required"
        end

        scanner.update!(active: active)

        event!(
          scanner,
          active ? "ScannerActivated" : "ScannerDeactivated",
          rationale
        )

        scanner
      end
    end

    def authorise_target!(scanner_id:, configuration_item_id:,
                          rationale:)
      authorize!(:approve)

      transaction do
        scanner = CyberScanner.lock.find(scanner_id)
        ci = CmdbConfigurationItem.find(configuration_item_id)

        unless eligible_configuration_item?(ci)
          raise ImportError, "Configuration item lifecycle is not eligible"
        end

        target = scanner.cyber_scan_targets
          .find_or_initialize_by(cmdb_configuration_item: ci)

        target.update!(
          authorised_by: @actor,
          rationale: rationale,
          active: true
        )

        event!(
          scanner, "TargetAuthorised", rationale,
          { configuration_item_id: ci.id }
        )

        target
      end
    end

    def revoke_target!(target_id:, rationale:)
      authorize!(:approve)

      transaction do
        target = CyberScanTarget.lock.find(target_id)
        target.update!(active: false)

        event!(
          target.cyber_scanner,
          "TargetRevoked",
          rationale,
          { configuration_item_id:
              target.cmdb_configuration_item_id }
        )

        target
      end
    end

    def import!(scanner_id:, content:, format: "Generic",
                assessed_at: nil)
      authorize!(:manage)

      unless content.is_a?(String) &&
             content.bytesize.between?(1, MAX_BYTES)
        raise ImportError, "Invalid assessment file size"
      end

      adapted = AssessmentAdapter.call(
        content: content,
        format: format,
        assessed_at: assessed_at
      )

      sha = adapted.source_sha256

      payload = JSON.parse(adapted.content, max_nesting: 20)

      unless payload.is_a?(Hash) &&
             payload["schema_version"] == 1
        raise ImportError, "Unsupported assessment schema"
      end

      execution_id = required_text(
        payload["execution_id"], "Execution ID", 200
      )

      assessed_at = Time.iso8601(
        required_text(payload["assessed_at"], "Assessment time", 50)
      )

      if assessed_at > 5.minutes.from_now
        raise ImportError, "Assessment timestamp is in the future"
      end

      rows = payload["observations"]

      unless rows.is_a?(Array) &&
             rows.length.between?(1, MAX_OBSERVATIONS)
        raise ImportError, "Invalid observation population"
      end

      normalised = rows.map { |row| normalise(row) }

      fingerprints = normalised.map do |row|
        row.fetch(:fingerprint)
      end

      if fingerprints.uniq.length != fingerprints.length
        raise ImportError, "Duplicate observation in assessment"
      end

      transaction do
        scanner = CyberScanner.lock.find(scanner_id)

        raise ImportError, "Scanner inactive" unless scanner.active?

        unless scanner.provider == adapted.format ||
               %w[Generic Other].include?(scanner.provider)
          raise ImportError, "Assessment format does not match scanner provider"
        end

        existing = scanner.cyber_assessment_runs
          .find_by(execution_id: execution_id)

        if existing
          unless existing.source_sha256 == sha &&
                 existing.assessed_at.to_i == assessed_at.to_i
            raise ImportError, "Execution identity conflict"
          end

          next existing
        end

        if scanner.cyber_assessment_runs.exists?(
          source_sha256: sha
        )
          raise ImportError, "Assessment already imported"
        end

        correlated = normalised.map do |row|
          [ row, correlate(scanner, row) ]
        end

        partial = correlated.any? do |_row, result|
          result[:status] != "Matched"
        end

        assessment = scanner.cyber_assessment_runs.create!(
          execution_id: execution_id,
          source_sha256: sha,
          assessed_at: assessed_at,
          imported_at: Time.current,
          imported_by: @actor,
          observation_count: rows.length,
          status: partial ? "Partial" : "Imported"
        )

        correlated.each do |row, result|
          observation =
            assessment.cyber_security_observations.create!(row)

          resolution!(observation, **result)
        end

        event!(
          scanner,
          "AssessmentImported",
          "Structured assessment evidence imported",
          {
            sha256: sha,
            source_format: adapted.format,
            normalised_sha256: Digest::SHA256.hexdigest(
              adapted.content
            ),
            observations: rows.length,
            status: assessment.status
          },
          assessment
        )

        assessment
      end

    rescue AssessmentAdapter::AdapterError,
           JSON::ParserError, ArgumentError => error
      raise ImportError, "Invalid assessment: #{error.message}"
    end

    def reconcile!(observation_id:)
      authorize!(:manage)

      transaction do
        observation = CyberSecurityObservation.find(observation_id)

        scanner = observation.cyber_assessment_run.cyber_scanner

        raise ImportError, "Scanner inactive" unless scanner.active?

        latest = observation.latest_resolution

        if latest &&
           %w[Registered Existing Recurrence].include?(latest.status)
          raise ImportError, "Observation already registered"
        end

        result = correlate(
          scanner,
          observation.attributes.symbolize_keys
        )

        resolution = resolution!(observation, **result)

        event!(
          scanner,
          "ObservationReconciled",
          resolution.rationale,
          {
            observation_id: observation.id,
            status: resolution.status
          },
          observation.cyber_assessment_run
        )

        resolution
      end
    end

    def register_finding!(observation_id:, owner_id:, due_at:)
      authorize!(:manage)

      transaction do
        observation = CyberSecurityObservation.find(observation_id)
        assessment = observation.cyber_assessment_run
        scanner = assessment.cyber_scanner

        raise ImportError, "Scanner inactive" unless scanner.active?

        result = correlate(
          scanner,
          observation.attributes.symbolize_keys
        )

        unless result[:status] == "Matched"
          raise ImportError, "Observation is not in authorised scope"
        end

        ci = result.fetch(:cmdb_configuration_item)

        previous = observation.latest_resolution

        if previous&.cyber_finding_id
          next previous
        end

        management = VulnerabilityManagement.new(
          actor: @actor, roles: @roles
        )

        vulnerability = CyberVulnerability.find_by(
          reference: observation.vulnerability_reference
        )

        vulnerability ||= management.register_vulnerability!(
          reference: observation.vulnerability_reference,
          title: observation.title,
          description: observation.description,
          remediation_guidance: observation.remediation_guidance,
          cvss_score: observation.cvss_score,
          severity: "Medium"
        )

        finding = CyberFinding.find_by(
          cyber_vulnerability: vulnerability,
          cmdb_configuration_item: ci
        )

        if finding
          if finding.status == "Closed" &&
             (finding.closed_at.blank? ||
              observation.cyber_assessment_run.assessed_at <= finding.closed_at)
            raise ImportError,
              "Historical observation does not establish recurrence"
          end

          status = finding.status == "Closed" ?
            "Recurrence" : "Existing"

          rationale = if status == "Recurrence"
            "Previously closed finding observed again; " \
            "governance review and reopening required"
          else
            "Observation associated with existing finding"
          end
        else
          finding = management.register_finding!(
            vulnerability_id: vulnerability.id,
            configuration_item_id: ci.id,
            owner_id: owner_id,
            priority: priority(observation.cvss_score),
            evidence: observation.evidence,
            due_at: due_at
          )

          status = "Registered"
          rationale = "Finding registered from assessment evidence"
        end

        resolution = resolution!(
          observation,
          status: status,
          rationale: rationale,
          cmdb_configuration_item: ci,
          cyber_finding: finding
        )

        event!(
          scanner,
          "ObservationRegistered",
          rationale,
          {
            observation_id: observation.id,
            finding_id: finding.id,
            status: status
          },
          assessment
        )

        resolution
      end
    end

    private

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor,
        roles: @roles,
        permission: permission
      )
    end

    def transaction(&block)
      ApplicationRecord.transaction do
        ApplicationRecord.connection.execute(
          "SELECT pg_advisory_xact_lock(" \
          "#{VulnerabilityManagement::LOCK_KEY})"
        )

        block.call
      end
    end

    def required_text(value, label, maximum)
      unless value.is_a?(String) &&
             value.strip.present? &&
             value.length <= maximum &&
             !value.include?("\u0000")
        raise ImportError, "Invalid #{label}"
      end

      value.strip
    end

    def normalise(row)
      raise ImportError, "Invalid observation" unless row.is_a?(Hash)

      type = required_text(
        row["identity_type"], "Identity type", 30
      )

      unless %w[canonical_key fqdn ci_id].include?(type)
        raise ImportError, "Unsupported identity type"
      end

      identity = required_text(
        row["asset_identity"], "Asset identity", 255
      )

      identity = identity.downcase.delete_suffix(".") if
        type == "fqdn"

      reference = required_text(
        row["vulnerability_reference"],
        "Vulnerability reference", 100
      ).upcase

      unless reference.match?(/\A[A-Z0-9][A-Z0-9:_.-]*\z/)
        raise ImportError, "Invalid vulnerability reference"
      end

      score = row["cvss_score"]

      unless score.nil?
        unless score.is_a?(Numeric)
          raise ImportError, "CVSS must be numeric"
        end

        score = BigDecimal(score.to_s)

        unless score.between?(0, 10) &&
               score == score.round(1)
          raise ImportError, "Invalid CVSS score"
        end
      end

      evidence = required_text(
        row["evidence"], "Evidence", 20_000
      )

      if evidence.length < 10
        raise ImportError, "Insufficient observation evidence"
      end

      {
        fingerprint: Digest::SHA256.hexdigest(
          JSON.generate([ type, identity, reference ])
        ),
        identity_type: type,
        asset_identity: identity,
        vulnerability_reference: reference,
        title: required_text(row["title"], "Title", 200),
        description: required_text(
          row["description"], "Description", 20_000
        ),
        remediation_guidance: required_text(
          row["remediation_guidance"],
          "Remediation guidance", 20_000
        ),
        cvss_score: score,
        evidence: evidence,
        source_payload: row
      }
    end

    def correlate(scanner, row)
      identity = row.fetch(:asset_identity)

      candidates = case row.fetch(:identity_type)
      when "ci_id"
        unless identity.match?(/\A[1-9][0-9]{0,17}\z/)
          raise ImportError, "Invalid configuration item ID"
        end

        CmdbConfigurationItem.where(id: identity.to_i)
      when "canonical_key"
        CmdbConfigurationItem.where(canonical_key: identity)
      when "fqdn"
        CmdbConfigurationItem.where(
          "LOWER(fqdn) = ?", identity.downcase
        )
      end

      matches = candidates.limit(2).to_a

      if matches.empty?
        return {
          status: "Unmatched",
          rationale: "No exact CMDB identity match"
        }
      end

      if matches.length > 1
        return {
          status: "Ambiguous",
          rationale: "Multiple CMDB identity matches"
        }
      end

      ci = matches.first

      unless eligible_configuration_item?(ci)
        return {
          status: "OutOfScope",
          rationale: "Configuration item lifecycle is not eligible",
          cmdb_configuration_item: ci
        }
      end

      unless scanner.cyber_scan_targets.active.exists?(
        cmdb_configuration_item_id: ci.id
      )
        return {
          status: "OutOfScope",
          rationale: "Configuration item not authorised",
          cmdb_configuration_item: ci
        }
      end

      {
        status: "Matched",
        rationale: "Exact identity and authorised scope verified",
        cmdb_configuration_item: ci
      }
    end

    def eligible_configuration_item?(ci)
      return false if ci.has_attribute?(:retired_at) &&
                      ci.retired_at.present?

      fields = %w[lifecycle_status status].select do |field|
        ci.has_attribute?(field)
      end

      return false if fields.empty?

      states = fields.map do |field|
        ci.public_send(field).to_s.strip.downcase
      end

      return false if states.any?(&:empty?)

      excluded = %w[
        retired decommissioned disposed deleted archived
      ]

      (states & excluded).empty?
    end

    def priority(score)
      return "Medium" if score.nil?
      return "Critical" if score >= 9
      return "High" if score >= 7
      return "Medium" if score >= 4

      "Low"
    end

    def resolution!(observation, status:, rationale:,
                    cmdb_configuration_item: nil,
                    cyber_finding: nil)
      observation.cyber_observation_resolutions.create!(
        status: status,
        rationale: rationale,
        cmdb_configuration_item: cmdb_configuration_item,
        cyber_finding: cyber_finding,
        resolved_by: @actor,
        resolved_at: Time.current
      )
    end

    def event!(scanner, action, rationale, details = {},
               assessment = nil)
      CyberAssessmentEvent.create!(
        cyber_scanner: scanner,
        cyber_assessment_run: assessment,
        actor: @actor,
        action: action,
        rationale: required_text(
          rationale, "Governance rationale", 20_000
        ),
        details: details,
        occurred_at: Time.current
      )
    end
  end
end
