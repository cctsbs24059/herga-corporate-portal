# frozen_string_literal: true

require "set"

module ActiveDirectory
  class NestedGroupResolution
    class ResolutionError < StandardError; end

    MAX_DEPTH = 64
    MAX_GROUPS = 100_000

    Result = Struct.new(
      :root_group_id,
      :group_ids,
      :user_ids,
      :unresolved_membership_ids,
      :cycle_detected,
      :truncated,
      keyword_init: true
    )

    def initialize(group:)
      unless group.is_a?(DirectoryGroup) &&
             group.persisted? &&
             group.active?
        raise ResolutionError, "An active persisted group is required"
      end

      @group = group
    end

    def call
      visited = Set.new
      active_path = Set.new
      groups = Set.new
      users = Set.new
      unresolved = Set.new

      cycle_detected = false
      truncated = false

      stack = [ [ :enter, @group.id, 0 ] ]

      until stack.empty?
        action, group_id, depth = stack.pop

        if action == :exit
          active_path.delete(group_id)
          next
        end

        if active_path.include?(group_id)
          cycle_detected = true
          next
        end

        next if visited.include?(group_id)

        if depth > MAX_DEPTH || visited.size >= MAX_GROUPS
          truncated = true
          next
        end

        visited.add(group_id)
        active_path.add(group_id)

        stack << [ :exit, group_id, depth ]

        groups.add(group_id) unless group_id == @group.id

        memberships = DirectoryGroupMembership.active
          .where(directory_group_id: group_id)
          .includes(
            :member_directory_user,
            :member_directory_group
          )

        memberships.each do |membership|
          if !membership.resolved?
            unresolved.add(membership.id)

          elsif membership.member_type == "User"
            member = membership.member_directory_user

            if member&.active?
              users.add(member.id)
            else
              unresolved.add(membership.id)
            end

          elsif membership.nested_group?
            member = membership.member_directory_group

            if member&.active?
              stack << [ :enter, member.id, depth + 1 ]
            else
              unresolved.add(membership.id)
            end
          end
        end
      end

      Result.new(
        root_group_id: @group.id,
        group_ids: groups.to_a.sort.freeze,
        user_ids: users.to_a.sort.freeze,
        unresolved_membership_ids: unresolved.to_a.sort.freeze,
        cycle_detected: cycle_detected,
        truncated: truncated
      ).freeze
    end
  end
end
