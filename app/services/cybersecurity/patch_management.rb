module Cybersecurity
  class PatchManagement
    class WorkflowConflict < StandardError; end

    DEADLINE_DAYS = {
      "Critical" => 7,
      "High" => 14,
      "Medium" => 30,
      "Low" => 90
    }.freeze

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles
      authorize!(:read)
    end

    def register_patch!(reference:, vendor:, product:, title:,
                        severity:, description:, applicability:,
                        released_on:)
      authorize!(:manage)

      date = Date.iso8601(released_on.to_s)

      conflict!("Future release date") if date > Date.current

      transaction do
        patch = CyberPatch.create!(
          reference: reference,
          vendor: vendor,
          product: product,
          title: title,
          severity: severity,
          description: description,
          applicability: applicability,
          released_on: date,
          registered_by: @actor
        )

        event!(patch, "PatchRegistered",
          "Enterprise patch catalogue entry registered")

        patch
      end
    rescue Date::Error
      conflict!("Invalid patch release date")
    end

    def register_exposure!(patch_id:, configuration_item_id:,
                           owner_id:, evidence:, assessed_at:,
                           finding_id: nil)
      authorize!(:manage)

      transaction do
        patch = CyberPatch.find(patch_id)
        ci = CmdbConfigurationItem.find(configuration_item_id)

        eligible_ci!(ci)

        assessed = parse_time(assessed_at)

        conflict!("Future assessment timestamp") if
          assessed > Time.current

        conflict!("Assessment predates patch release") if
          assessed.to_date < patch.released_on

        finding = nil

        if finding_id.present?
          finding = CyberFinding.find(finding_id)

          conflict!("Finding configuration item mismatch") unless
            finding.cmdb_configuration_item_id == ci.id

          conflict!("Closed vulnerability finding") if
            finding.status == "Closed"
        end

        exposure = CyberPatchExposure.create!(
          cyber_patch: patch,
          cmdb_configuration_item: ci,
          cyber_finding: finding,
          owner: User.find(owner_id),
          registered_by: @actor,
          evidence: text!(evidence),
          priority: patch.severity,
          assessed_at: assessed,
          due_at: assessed + DEADLINE_DAYS.fetch(patch.severity).days
        )

        event!(exposure, "ExposureRegistered",
          "Missing patch exposure registered",
          { evidence: evidence, assessed_at: assessed })

        exposure
      end
    end

    def register_campaign!(title:, description:, owner_id:, due_at:)
      authorize!(:manage)

      transaction do
        campaign = CyberPatchCampaign.create!(
          title: title,
          description: text!(description),
          owner: User.find(owner_id),
          registered_by: @actor,
          due_at: future_time!(due_at)
        )

        event!(campaign, "CampaignRegistered",
          "Patch remediation campaign registered")

        campaign
      end
    end

    def assign!(id:, campaign_id:, rationale:)
      authorize!(:manage)

      transaction do
        exposure = CyberPatchExposure.lock.find(id)
        campaign = CyberPatchCampaign.lock.find(campaign_id)

        owner!(exposure)
        status!(exposure, "Missing")
        eligible_ci!(exposure.cmdb_configuration_item)

        conflict!("Campaign must be Draft") unless
          campaign.status == "Draft"

        conflict!("Campaign owner mismatch") unless
          campaign.owner_id == exposure.owner_id

        conflict!("Campaign exceeds remediation deadline") if
          campaign.due_at > exposure.due_at

        exposure.update!(
          cyber_patch_campaign: campaign,
          status: "Planned"
        )

        event!(exposure, "CampaignAssigned", rationale,
          { campaign_id: campaign.id })

        exposure
      end
    end

    def approve_campaign!(id:, rationale:)
      authorize!(:approve)

      transaction do
        campaign = CyberPatchCampaign.lock.find(id)

        independent!(campaign)
        status!(campaign, "Draft")

        conflict!("Campaign has no exposures") unless
          campaign.cyber_patch_exposures.exists?

        conflict!("Campaign deadline has expired") unless
          campaign.due_at > Time.current

        campaign.update!(
          status: "Approved",
          approved_by: @actor,
          approved_at: Time.current
        )

        event!(campaign, "CampaignApproved", rationale)

        campaign
      end
    end

    def schedule!(id:, change_request_id:, scheduled_at:, rationale:)
      authorize!(:manage)

      transaction do
        exposure = CyberPatchExposure.lock.find(id)

        owner!(exposure)
        status!(exposure, "Planned")
        eligible_ci!(exposure.cmdb_configuration_item)

        campaign = exposure.cyber_patch_campaign

        conflict!("Approved campaign required") unless
          campaign&.status == "Approved"

        change = ChangeRequest.lock.find(change_request_id)

        conflict!("Change must be authorised or scheduled") unless
          %w[Authorised Scheduled].include?(change.status)

        validate_change_approval!(change)

        linked = ChangeConfigurationItem.where(
          change_request_id: change.id,
          cmdb_configuration_item_id:
            exposure.cmdb_configuration_item_id
        ).exists?

        conflict!("Change does not cover configuration item") unless
          linked

        scheduled = future_time!(scheduled_at)

        validate_change_window!(change, scheduled)

        conflict!("Schedule exceeds campaign deadline") if
          scheduled > campaign.due_at

        conflict!("Schedule exceeds exposure deadline") if
          scheduled > exposure.due_at

        exposure.update!(
          change_request: change,
          scheduled_at: scheduled,
          status: "Scheduled"
        )

        event!(exposure, "DeploymentScheduled", rationale,
          { change_request_id: change.id, scheduled_at: scheduled })

        exposure
      end
    end

    def deploy!(id:, evidence:)
      authorize!(:manage)

      transaction do
        exposure = CyberPatchExposure.lock.find(id)

        owner!(exposure)
        status!(exposure, "Scheduled")
        eligible_ci!(exposure.cmdb_configuration_item)

        conflict!("Deployment precedes scheduled time") if
          exposure.scheduled_at.blank? ||
          exposure.scheduled_at > Time.current

        conflict!("Linked change request required") unless
          exposure.change_request_id

        change = ChangeRequest.lock.find(
          exposure.change_request_id
        )

        conflict!("Successfully implemented change required") unless
          change.status == "Implemented"

        validate_change_approval!(change)

        validate_change_scope!(
          change, exposure.cmdb_configuration_item_id
        )

        validate_change_window!(
          change, exposure.scheduled_at
        )

        implementation = validate_implementation!(
          change, exposure.scheduled_at
        )

        exposure.update!(
          status: "Deployed",
          deployment_evidence: text!(evidence),
          deployed_by: @actor,
          deployed_at: Time.current
        )

        event!(exposure, "DeploymentRecorded",
          "Patch deployment evidence submitted",
          {
            evidence: evidence,
            change_request_id: change.id,
            implementation_record_id: implementation.id,
            implementation_completed_at: implementation.occurred_at
          })

        exposure
      end
    end

    def verify!(id:, result:, evidence:)
      authorize!(:approve)

      transaction do
        exposure = CyberPatchExposure.lock.find(id)

        status!(exposure, "Deployed")
        independent!(exposure)

        conflict!("Deployment actor cannot verify") if
          exposure.deployed_by_id == @actor.id

        conflict!("Invalid verification result") unless
          %w[Passed Failed].include?(result)

        eligible_ci!(exposure.cmdb_configuration_item)

        verification = exposure.cyber_patch_verifications.create!(
          result: result,
          evidence: text!(evidence),
          verified_by: @actor,
          verified_at: Time.current
        )

        if result == "Passed"
          conflict!("Linked change required for verification") unless
            exposure.change_request_id

          change = ChangeRequest.lock.find(
            exposure.change_request_id
          )

          conflict!("Implemented change required for verification") unless
            change.status == "Implemented"

          validate_change_approval!(change)

          validate_change_scope!(
            change, exposure.cmdb_configuration_item_id
          )

          validate_change_window!(
            change, exposure.scheduled_at
          )

          validate_implementation!(
            change, exposure.scheduled_at
          )

          exposure.update!(
            status: "Verified",
            verified_by: @actor,
            verified_at: Time.current
          )

          exposure.cyber_patch_exceptions
            .where(status: "Approved")
            .find_each do |exception|
              exception.update!(
                status: "Revoked",
                revoked_at: Time.current
              )
            end

          exposure.cyber_patch_exceptions
            .where(status: "Requested")
            .find_each do |exception|
              exception.update!(
                status: "Rejected",
                decision_rationale:
                  "Exposure independently verified"
              )
            end
        else
          exposure.update!(
            status: "Missing",
            cyber_patch_campaign: nil,
            change_request: nil,
            scheduled_at: nil,
            deployed_at: nil,
            deployed_by: nil,
            deployment_evidence: nil,
            verified_at: nil,
            verified_by: nil
          )
        end

        event!(exposure, "Verification#{result}",
          evidence, { verification_id: verification.id })

        exposure
      end
    end

    def request_exception!(id:, rationale:, expires_at:)
      authorize!(:manage)

      transaction do
        exposure = CyberPatchExposure.lock.find(id)

        owner!(exposure)

        conflict!("Verified exposure") if
          exposure.status == "Verified"

        conflict!("Existing exception or request") if
          exposure.current_exception? ||
          exposure.cyber_patch_exceptions
            .where(status: "Requested").exists?

        expiry = future_time!(expires_at)

        conflict!("Maximum exception duration is 90 days") if
          expiry > Time.current + 90.days

        exception = exposure.cyber_patch_exceptions.create!(
          requested_by: @actor,
          rationale: text!(rationale),
          requested_at: Time.current,
          expires_at: expiry
        )

        event!(exposure, "ExceptionRequested", rationale,
          { exception_id: exception.id })

        exception
      end
    end

    def decide_exception!(id:, decision:, rationale:)
      authorize!(:approve)

      transaction do
        exception = CyberPatchException.find(id)
        exposure = CyberPatchExposure.lock.find(
          exception.cyber_patch_exposure_id
        )

        exception.lock!

        independent!(exposure)

        conflict!("Independent exception approval required") if
          exception.requested_by_id == @actor.id

        status!(exception, "Requested")

        conflict!("Verified exposure") if
          exposure.status == "Verified"

        conflict!("Invalid exception decision") unless
          %w[Approved Rejected].include?(decision)

        if decision == "Approved"
          conflict!("Exception has expired") unless
            exception.expires_at > Time.current

          conflict!("Existing approved exception") if
            exposure.current_exception?
        end

        exception.update!(
          status: decision,
          approved_by: @actor,
          approved_at: Time.current,
          decision_rationale: text!(rationale)
        )

        event!(exposure, "Exception#{decision}", rationale,
          { exception_id: exception.id })

        exception
      end
    end

    def revoke_exception!(id:, rationale:)
      authorize!(:approve)

      transaction do
        exception = CyberPatchException.find(id)
        exposure = CyberPatchExposure.lock.find(
          exception.cyber_patch_exposure_id
        )

        exception.lock!
        status!(exception, "Approved")

        exception.update!(
          status: "Revoked",
          revoked_at: Time.current
        )

        event!(exposure, "ExceptionRevoked", rationale,
          { exception_id: exception.id })

        exception
      end
    end

    def close_campaign!(id:, rationale:)
      authorize!(:approve)

      transaction do
        campaign = CyberPatchCampaign.lock.find(id)

        independent!(campaign)
        status!(campaign, "Approved")

        conflict!("Campaign contains unverified exposures") if
          campaign.cyber_patch_exposures.open.exists?

        # A failed verification may have removed an exposure
        # from the current campaign membership.
        original_ids = CyberPatchEvent.where(
          action: "CampaignAssigned"
        ).where(
          "details ->> 'campaign_id' = ?", campaign.id.to_s
        ).pluck(:cyber_patch_exposure_id).compact.uniq

        conflict!("Campaign has no historical exposure scope") if
          original_ids.empty?

        original_scope = CyberPatchExposure.where(id: original_ids)

        conflict!("Original campaign scope is incomplete") unless
          original_scope.count == original_ids.size

        conflict!("Original campaign scope remains unresolved") if
          original_scope.where.not(status: "Verified").exists?

        campaign.update!(
          status: "Closed",
          closed_by: @actor,
          closed_at: Time.current
        )

        event!(campaign, "CampaignClosed", rationale)

        campaign
      end
    end

    private

    def validate_change_approval!(change)
      conflict!("Independent change approval required") unless
        change.approved_by_id.present? &&
        change.approved_at.present? &&
        change.approved_by_id != change.requested_by_id &&
        change.approved_at <= Time.current
    end

    def validate_change_scope!(change, configuration_item_id)
      linked = ChangeConfigurationItem.where(
        change_request_id: change.id,
        cmdb_configuration_item_id: configuration_item_id
      ).exists?

      conflict!("Change no longer covers configuration item") unless
        linked
    end

    def validate_change_window!(change, scheduled)
      window = change.change_maintenance_window

      conflict!("Approved maintenance window required") unless
        window && window.window_type == "Maintenance"

      start_at = change.planned_start_at
      end_at = change.planned_end_at

      conflict!("Valid change implementation period required") unless
        start_at && end_at && end_at > start_at

      conflict!("Change period exceeds maintenance window") unless
        start_at >= window.starts_at &&
        end_at <= window.ends_at

      conflict!("Patch schedule outside change period") unless
        scheduled &&
        scheduled >= start_at &&
        scheduled < end_at

      conflict!("Patch schedule predates change approval") if
        scheduled < change.approved_at

      blackout = ChangeMaintenanceWindow
        .where(window_type: "Blackout")
        .overlapping(start_at, end_at)
        .exists?

      conflict!("Change conflicts with blackout period") if blackout
    end

    def validate_implementation!(change, scheduled)
      records = change.change_implementation_records

      completed = records.where(operation: "Completed")
        .order(occurred_at: :desc, id: :desc).first

      conflict!("Completion evidence required") unless completed

      started = records.where(operation: "Started")
        .where("occurred_at <= ?", completed.occurred_at)
        .order(occurred_at: :desc, id: :desc).first

      conflict!("Implementation start evidence required") unless started

      conflict!("Implementation predates approved schedule") if
        started.occurred_at < scheduled

      conflict!("Implementation occurred outside approved period") unless
        started.occurred_at >= change.planned_start_at &&
        completed.occurred_at <= change.planned_end_at &&
        completed.occurred_at <= Time.current

      adverse = records.where(
        operation: %w[
          Failed RolledBack RollbackFailed
          Unscheduled Rescheduled
        ]
      ).where(
        "occurred_at > ? OR (occurred_at = ? AND id > ?)",
        started.occurred_at,
        started.occurred_at,
        started.id
      ).exists?

      conflict!("Implementation history contains adverse outcome") if
        adverse

      completed
    end

    def eligible_ci!(ci)
      invalid = ci.status.blank? ||
        %w[Retired Decommissioned Disposed Deleted Archived]
          .include?(ci.status) ||
        (ci.respond_to?(:retired_at) && ci.retired_at.present?)

      conflict!("Ineligible configuration item") if invalid
    end

    def authorize!(permission)
      Authorization.authorize!(
        actor: @actor, roles: @roles,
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

    def owner!(record)
      unless record.owner_id == @actor.id
        raise Authorization::AccessDenied, "Record owner required"
      end
    end

    def independent!(record)
      conflict!("Independent approval required") if
        [ record.owner_id, record.registered_by_id ].include?(@actor.id)
    end

    def status!(record, expected)
      conflict!("Expected #{expected}; found #{record.status}") unless
        record.status == expected
    end

    def text!(value)
      conflict!("Text must contain 10 to 20000 characters") unless
        value.is_a?(String) &&
        value.strip.length.between?(10, 20_000)

      value.strip
    end

    def parse_time(value)
      time = if value.respond_to?(:to_time)
        value.to_time
      else
        Time.zone.parse(value.to_s)
      end

      conflict!("Invalid timestamp") unless time

      time
    rescue ArgumentError, TypeError
      conflict!("Invalid timestamp")
    end

    def future_time!(value)
      time = parse_time(value)
      conflict!("Future timestamp required") unless time > Time.current
      time
    end

    def conflict!(message)
      raise WorkflowConflict, message
    end

    def event!(record, action, rationale, details = {})
      subject = case record
      when CyberPatch
        { cyber_patch: record }
      when CyberPatchCampaign
        { cyber_patch_campaign: record }
      when CyberPatchExposure
        { cyber_patch_exposure: record }
      else
        conflict!("Invalid audit subject")
      end

      CyberPatchEvent.create!(
        **subject,
        actor: @actor,
        action: action,
        rationale: text!(rationale),
        details: details,
        occurred_at: Time.current
      )
    end
  end
end
