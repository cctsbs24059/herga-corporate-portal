module Cybersecurity
  class PatchReporting
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor, roles: roles, permission: :read
      )
    end

    def call(now: Time.current)
      exposures = CyberPatchExposure.all
      open = exposures.open

      total = exposures.count
      verified = exposures.where(status: "Verified").count

      deferred_ids = CyberPatchException.current(now: now)
        .select(:cyber_patch_exposure_id)

      {
        catalogue_entries: CyberPatch.count,
        assessed_exposures: total,
        open_exposures: open.count,
        critical_exposures: open.where(priority: "Critical").count,
        overdue_exposures: open.where("due_at < ?", now).count,
        deferred_exposures: open.where(id: deferred_ids).count,
        actionable_overdue: open.where("due_at < ?", now)
          .where.not(id: deferred_ids).count,
        affected_configuration_items:
          open.distinct.count(:cmdb_configuration_item_id),
        scheduled_exposures: open.where(status: "Scheduled").count,
        pending_verification: open.where(status: "Deployed").count,
        verified_exposures: verified,
        approved_campaigns:
          CyberPatchCampaign.where(status: "Approved").count,
        failed_verifications:
          CyberPatchVerification.where(result: "Failed").count,
        verified_exposure_rate:
          total.zero? ? nil : (100.0 * verified / total).round(1)
      }
    end
  end
end
