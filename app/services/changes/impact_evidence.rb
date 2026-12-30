module Changes
  class ImpactEvidence
    MAX_ROOTS = 50
    DEPTH = 3

    def self.call(change:)
      roots = change.cmdb_configuration_items
        .where.not(status: "Retired")
        .order(:id)

      root_count = roots.count

      affected = []
      confirmed = {}
      candidates = {}
      truncated = root_count > MAX_ROOTS

      roots.limit(MAX_ROOTS).each do |ci|
        result = Cmdb::ImpactAnalysis.call(
          ci_id: ci.id,
          depth: DEPTH,
          include_candidates: true
        )

        affected |= result.fetch(:affected_ci_ids)

        truncated ||= result.fetch(:traversal_truncated)

        {
          approved_service_exposures: confirmed,
          candidate_service_exposures: candidates
        }.each do |key, destination|
          result.fetch(key).each do |exposure|
            id = exposure.fetch(:service_id)

            destination[id] = {
              service_id: id,
              identifier: exposure.fetch(:service_identifier),
              name: exposure.fetch(:service_name),
              status: exposure.fetch(:service_status),
              criticality: exposure.fetch(:criticality)
            }
          end
        end
      end

      {
        assessed_at: Time.current.iso8601,
        depth: DEPTH,
        linked_root_count: root_count,
        assessed_root_count: [ root_count, MAX_ROOTS ].min,
        affected_ci_count: affected.size,
        affected_ci_ids: affected.sort,
        confirmed_services: confirmed.values,
        candidate_services: candidates.values,
        truncated: truncated,
        interpretation: "Potential dependency exposure, not a confirmed outage"
      }
    end
  end
end
