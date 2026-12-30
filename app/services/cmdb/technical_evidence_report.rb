module Cmdb
  class TechnicalEvidenceReport
    def initialize(actor:, roles:, now: Time.current)
      Cmdb::GovernanceAuthorization.authorize!(
        actor: actor,
        roles: roles
      )

      raise SecurityError, "Portal administrator required" unless
        Array(roles).map(&:to_s).include?("portal_admin")

      @now = now
    end

    def call
      ids = CmdbServiceDependency.distinct.pluck(
        :cmdb_configuration_item_id
      )

      references = CmdbSourceReference.where(
        cmdb_configuration_item_id: ids,
        status: "Active"
      ).order(:id).group_by(&:cmdb_configuration_item_id)

      engine = TechnicalEvidenceEngine.new(now: @now)

      rows = CmdbConfigurationItem.where(id: ids).order(:id).map do |item|
        observations = Array(references[item.id]).map do |reference|
          evidence = engine.call(
            configuration_item: item,
            reference: reference
          )

          policy = ResourceLifecyclePolicy.assess(
            lifecycle_status: item.status,
            source_identity_verified:
              evidence.present? &&
              evidence[:resource_identity_verified] == true,
            source_record_type: reference.source_record_type,
            evidence: evidence,
            now: @now
          )

          {
            reference_id: reference.id,
            source_record_type: reference.source_record_type,
            evidence: evidence,
            policy: policy
          }
        end

        blockers = observations.flat_map do |entry|
          entry.fetch(:policy).fetch(:blockers)
        end.uniq

        blockers << "ActiveSourceReferenceMissing" if
          observations.empty?

        {
          configuration_item_id: item.id,
          name: item.name,
          lifecycle_status: item.status,
          observations: observations,
          blockers: blockers.sort,
          eligible_for_review:
            observations.any? && blockers.empty?,
          automatic_activation_authorised: false
        }
      end

      observations = rows.flat_map { |row| row[:observations] }

      {
        resources_assessed: rows.size,
        observations_resolved:
          observations.count { |entry| entry[:evidence].present? },
        current_observations: observations.count do |entry|
          time = entry.dig(:evidence, :observed_at)
          time.present? && (@now.to_time - time.to_time).between?(0, 900)
        end,
        eligible_for_review:
          rows.count { |row| row[:eligible_for_review] },
        blocker_distribution:
          rows.flat_map { |row| row[:blockers] }.tally.sort.to_h,
        automatic_activation_authorised: false,
        automatic_dependency_approval_authorised: false,
        resources: rows
      }
    end
  end
end
