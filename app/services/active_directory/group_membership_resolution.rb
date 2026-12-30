# frozen_string_literal: true

module ActiveDirectory
  class GroupMembershipResolution
    class ResolutionError < StandardError; end

    def initialize(forest:)
      unless forest.is_a?(DirectoryForest) && forest.persisted?
        raise ResolutionError, "A registered forest is required"
      end

      @domains = forest.directory_domains.to_a
      domain_ids = @domains.map(&:id)

      @users = DirectoryUser.where(
        directory_domain_id: domain_ids,
        status: "Active"
      ).to_a

      @groups = DirectoryGroup.where(
        directory_domain_id: domain_ids,
        status: "Active"
      ).to_a

      @by_dn = (@users + @groups).group_by do |record|
        record.distinguished_name.downcase
      end

      @by_sid = (@users + @groups).select do |record|
        record.object_sid.present?
      end.group_by(&:object_sid)
    end

    def call(group:, distinguished_name:)
      validate_group!(group)

      unless distinguished_name.is_a?(String) &&
             distinguished_name.valid_encoding? &&
             distinguished_name.present? &&
             !distinguished_name.match?(/[\x00-\x1f\x7f]/)
        raise ResolutionError, "Invalid member distinguished name"
      end

      dn = distinguished_name

      attributes = {
        member_distinguished_name: dn,
        identity_key: DirectoryGroupMembership.identity_key_for(dn),
        membership_type: "Direct",
        member_directory_user_id: nil,
        member_directory_group_id: nil,
        member_directory_domain_id: nil,
        member_object_guid: nil,
        member_object_sid: nil,
        member_type: "Unknown",
        resolution_status: "Unresolved",
        resolution_details: "No matching persistent identity"
      }

      candidates = @by_dn.fetch(dn.downcase, [])

      if candidates.length == 1
        return resolve_record(attributes, candidates.first)
      end

      if candidates.length > 1
        return attributes.merge(
          resolution_status: "Ambiguous",
          resolution_details: "Multiple distinguished name matches"
        ).freeze
      end

      sid = foreign_principal_sid(dn)

      if sid
        attributes.merge!(
          member_type: "Foreign Security Principal",
          member_object_sid: sid,
          resolution_details: "Foreign principal not resolved"
        )

        candidates = @by_sid.fetch(sid, [])

        # Built-in and other non-domain account SIDs are not
        # globally unique. Do not resolve them across domains.
        unless sid.match?(/\AS-1-5-21-\d+-\d+-\d+-\d+\z/)
          return attributes.merge(
            resolution_status: candidates.any? ? "Ambiguous" : "Unresolved",
            resolution_details: "SID is not a unique domain account SID"
          ).freeze
        end

        if candidates.length == 1
          return resolve_record(attributes, candidates.first)
        end

        if candidates.length > 1
          return attributes.merge(
            resolution_status: "Ambiguous",
            resolution_details: "Multiple SID matches"
          ).freeze
        end
      end

      attributes.freeze
    end

    private

    def validate_group!(group)
      unless group.is_a?(DirectoryGroup) &&
             group.persisted? &&
             @domains.any? { |domain| domain.id == group.directory_domain_id }
        raise ResolutionError, "Group is outside the registered forest"
      end
    end

    def foreign_principal_sid(dn)
      @domains.each do |domain|
        suffix = domain.dns_name.split(".").map do |label|
          "DC=#{label}"
        end.join(",")

        pattern = /\ACN=(S-1-\d+(?:-\d+)+),CN=ForeignSecurityPrincipals,#{Regexp.escape(suffix)}\z/i

        match = pattern.match(dn)

        return match[1].upcase if match
      end

      nil
    end

    def resolve_record(attributes, record)
      user = record.is_a?(DirectoryUser)

      attributes.merge(
        member_directory_user_id: user ? record.id : nil,
        member_directory_group_id: user ? nil : record.id,
        member_directory_domain_id: record.directory_domain_id,
        member_object_guid: record.ad_object_guid,
        member_object_sid: record.object_sid,
        member_type: user ? "User" : "Group",
        resolution_status: "Resolved",
        resolution_details: "Matched persistent directory identity"
      ).freeze
    end
  end
end
