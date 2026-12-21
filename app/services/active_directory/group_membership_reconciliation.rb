# frozen_string_literal: true

module ActiveDirectory
  class GroupMembershipReconciliation
    class ReconciliationError < StandardError; end

    MEMBER_ATTRIBUTES = %i[
      member_distinguished_name
      member_directory_user_id
      member_directory_group_id
      member_directory_domain_id
      member_object_guid
      member_object_sid
      member_type
      resolution_status
      resolution_details
    ].freeze

    Result = Struct.new(
      :group_id,
      :direct,
      :primary,
      :created,
      :updated,
      :unchanged,
      keyword_init: true
    )

    def initialize(group:, direct_result:, primary_relationships:,
                   primary_discovered_at:, resolver:, discovery_run: nil)
      @group = group
      @direct_result = direct_result
      @primary_relationships = primary_relationships
      @primary_discovered_at = primary_discovered_at
      @resolver = resolver
      @discovery_run = discovery_run
    end

    def call
      validate_inputs!

      direct = @direct_result.member_dns.map do |dn|
        @resolver.call(
          group: @group,
          distinguished_name: dn
        )
      end

      primary = @primary_relationships

      observations = direct.map do |attributes|
        [ attributes, @direct_result.discovered_at ]
      end

      observations.concat(
        primary.map do |attributes|
          [ attributes, @primary_discovered_at ]
        end
      )

      keys = observations.map do |attributes, _time|
        [
          attributes.fetch(:membership_type),
          attributes.fetch(:identity_key)
        ]
      end

      unless keys.uniq.length == keys.length
        raise ReconciliationError, "Duplicate membership observations"
      end

      counters = { created: 0, updated: 0, unchanged: 0 }

      DirectoryGroupMembership.transaction(requires_new: true) do
        @group.directory_domain.lock!
        @group.lock!

        validate_inputs!

        latest = @group.last_membership_discovery_at

        if latest && @direct_result.discovered_at < latest
          raise ReconciliationError, "Stale group membership observation"
        end

        existing = @group.directory_group_memberships.lock.index_by do |row|
          [ row.membership_type, row.identity_key ]
        end

        observations.each do |attributes, observed_at|
          type = attributes.fetch(:membership_type)
          key = attributes.fetch(:identity_key)

          unless key == DirectoryGroupMembership.identity_key_for(
            attributes.fetch(:member_distinguished_name)
          )
            raise ReconciliationError, "Membership identity mismatch"
          end

          row = existing[[ type, key ]]

          managed = attributes.slice(*MEMBER_ATTRIBUTES)

          if row
            if observed_at < row.last_discovered_at
              raise ReconciliationError, "Stale membership observation"
            end

            row.assign_attributes(managed)
            row.status = "Active"

            business_change = row.changed?

            row.directory_discovery_run = @discovery_run if @discovery_run
            row.last_discovered_at = observed_at
            row.save! if row.changed?

            counters[business_change ? :updated : :unchanged] += 1
          else
            @group.directory_group_memberships.create!(
              managed.merge(
                @discovery_run ? {
                  directory_discovery_run: @discovery_run
                } : {}
              ).merge(
                membership_type: type,
                identity_key: key,
                status: "Active",
                first_discovered_at: observed_at,
                last_discovered_at: observed_at
              )
            )

            counters[:created] += 1
          end
        end

        @group.update!(
          direct_member_count: direct.length,
          membership_discovery_status: "Successful",
          last_membership_discovery_at: @direct_result.discovered_at
        )
      end

      Result.new(
        group_id: @group.id,
        direct: direct.length,
        primary: primary.length,
        **counters
      ).freeze
    end

    private

    def validate_inputs!
      unless @group.is_a?(DirectoryGroup) &&
             @group.persisted? &&
             @group.active? &&
             @group.directory_domain.discovery_ready?
        raise ReconciliationError, "Group is not eligible for reconciliation"
      end

      unless @direct_result.is_a?(GroupMembershipDiscovery::Result) &&
             @direct_result.group_id == @group.id &&
             @direct_result.domain_id == @group.directory_domain_id
        raise ReconciliationError, "Direct observation scope mismatch"
      end

      if @discovery_run
        @discovery_run.reload

        unless @discovery_run.running? &&
               @discovery_run.discovery_type == "Groups" &&
               @discovery_run.directory_domain_id == @group.directory_domain_id &&
               @discovery_run.directory_forest_id == @group.directory_domain.directory_forest_id
          raise ReconciliationError,
                "Invalid membership discovery run"
        end
      end

      unless @primary_relationships.is_a?(Array)
        raise ReconciliationError, "Invalid primary relationships"
      end

      [ @direct_result.discovered_at, @primary_discovered_at ].each do |time|
        unless (time.is_a?(Time) ||
                time.is_a?(ActiveSupport::TimeWithZone)) &&
               time <= 5.minutes.from_now
          raise ReconciliationError, "Invalid observation timestamp"
        end
      end

      @primary_relationships.each do |attributes|
        unless attributes.is_a?(Hash) &&
               attributes[:directory_group_id] == @group.id &&
               attributes[:membership_type] == "Primary" &&
               attributes[:member_type] == "User" &&
               attributes[:resolution_status] == "Resolved" &&
               attributes[:member_directory_domain_id] == @group.directory_domain_id
          raise ReconciliationError, "Invalid primary membership scope"
        end
      end
    end
  end
end
