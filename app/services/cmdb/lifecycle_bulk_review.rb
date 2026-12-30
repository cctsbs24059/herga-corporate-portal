module Cmdb
  class LifecycleBulkReview
    MAXIMUM_BATCH_SIZE = 100

    def initialize(actor:, roles:)
      @actor = actor
      @roles = roles

      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )
    end

    def preview(configuration_item_ids:)
      GovernanceAuthorization.authorize!(
        actor: @actor,
        roles: @roles
      )

      ids = Array(configuration_item_ids).map do |value|
        Integer(value.to_s, 10)
      end

      raise ArgumentError, "Empty review batch" if ids.empty?

      if ids.any? { |id| id <= 0 }
        raise ArgumentError, "Invalid CI identifier"
      end

      if ids.uniq.size != ids.size
        raise ArgumentError, "Duplicate CI identifiers"
      end

      if ids.size > MAXIMUM_BATCH_SIZE
        raise ArgumentError, "Review batch exceeds limit"
      end

      assessment = LifecycleAssessment.new(
        actor: @actor,
        roles: @roles
      ).call

      index = assessment.fetch(:configuration_items).index_by do |row|
        row.fetch(:configuration_item_id)
      end

      missing = ids - index.keys

      if missing.any?
        raise ArgumentError, "Unknown configuration item identifiers"
      end

      selected = ids.map { |id| index.fetch(id) }

      {
        requested_items: ids.size,
        items: selected,
        governance_review_candidates: selected.count {
          |row| row[:governance_review_candidate]
        },
        blocked_items: selected.count {
          |row| !row[:governance_review_candidate]
        },
        execution_mode: "Preview only",
        lifecycle_transition_authorised: false,
        dependency_approval_authorised: false
      }
    end
  end
end
