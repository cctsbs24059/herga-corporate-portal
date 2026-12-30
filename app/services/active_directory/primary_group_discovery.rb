# frozen_string_literal: true

require "net/ldap"
require "set"

module ActiveDirectory
  class PrimaryGroupDiscovery
    class DiscoveryError < StandardError; end

    ATTRIBUTES = %w[
      objectGUID
      objectSid
      distinguishedName
      primaryGroupID
    ].freeze

    ACCOUNT_SID = /\AS-1-5-21-\d+-\d+-\d+-\d+\z/

    Result = Struct.new(
      :domain_id,
      :relationships,
      :observed,
      :unmatched_users,
      :unmatched_groups,
      :missing_primary_group,
      :discovered_at,
      keyword_init: true
    ) do
      def count
        relationships.length
      end
    end

    def initialize(domain:, connection: nil)
      unless domain.is_a?(DirectoryDomain) && domain.persisted?
        raise DiscoveryError, "A registered domain is required"
      end

      @domain = domain
      @connection = connection || DomainConnection.new(domain: domain)
    end

    def call
      @domain.reload

      unless @domain.discovery_ready?
        raise DiscoveryError, "Domain is not eligible for discovery"
      end

      unless @connection.domain_name.casecmp?(@domain.dns_name)
        raise DiscoveryError, "Connection domain mismatch"
      end

      users = DirectoryUser.where(
        directory_domain_id: @domain.id,
        status: "Active"
      ).group_by(&:ad_object_guid)

      groups = DirectoryGroup.where(
        directory_domain_id: @domain.id,
        status: "Active"
      ).group_by(&:object_sid)

      filter =
        Net::LDAP::Filter.eq("objectCategory", "person") &
        Net::LDAP::Filter.eq("objectClass", "user")

      entries = @connection.search(
        filter: filter,
        attributes: ATTRIBUTES,
        scope: Net::LDAP::SearchScope_WholeSubtree,
        size: 0
      )

      unless entries.is_a?(Array)
        raise DiscoveryError, "Invalid primary group population"
      end

      relationships = []
      seen = Set.new
      unmatched_users = 0
      unmatched_groups = 0
      missing_primary_group = 0

      entries.each do |entry|
        guid = decode_guid(scalar(entry, :objectguid))
        sid = decode_sid(scalar(entry, :objectsid))

        dn = scalar(entry, :distinguishedname)
          .dup.force_encoding(Encoding::UTF_8)

        unless dn.valid_encoding? &&
               dn.present? &&
               !dn.match?(/[\x00-\x1f\x7f]/) &&
               entry.dn.to_s.casecmp?(dn)
          raise DiscoveryError, "Invalid user distinguished name"
        end

        unless seen.add?(guid)
          raise DiscoveryError, "Duplicate user observation"
        end

        candidates = users.fetch(guid, [])

        unless candidates.length == 1
          unmatched_users += 1
          next
        end

        user = candidates.first

        unless user.object_sid == sid &&
               user.distinguished_name.casecmp?(dn)
          unmatched_users += 1
          next
        end

        rid = scalar(entry, :primarygroupid, optional: true)

        if rid.nil?
          missing_primary_group += 1
          next
        end

        unless rid.match?(/\A[0-9]{1,10}\z/)
          raise DiscoveryError, "Invalid primary group RID"
        end

        rid = Integer(rid, 10)

        unless rid.between?(1, 4_294_967_295)
          raise DiscoveryError, "Primary group RID out of range"
        end

        unless ACCOUNT_SID.match?(sid)
          unmatched_groups += 1
          next
        end

        group_sid = sid.sub(/-\d+\z/, "-#{rid}")

        matches = groups.fetch(group_sid, [])

        unless matches.length == 1
          unmatched_groups += 1
          next
        end

        group = matches.first

        relationships << {
          directory_group_id: group.id,
          membership_type: "Primary",
          member_type: "User",
          member_directory_user_id: user.id,
          member_directory_group_id: nil,
          member_directory_domain_id: user.directory_domain_id,
          member_object_guid: user.ad_object_guid,
          member_object_sid: user.object_sid,
          member_distinguished_name: dn,
          identity_key: DirectoryGroupMembership.identity_key_for(dn),
          resolution_status: "Resolved",
          resolution_details: "Matched domain account SID and primaryGroupID"
        }.freeze
      end

      Result.new(
        domain_id: @domain.id,
        relationships: relationships.freeze,
        observed: entries.length,
        unmatched_users: unmatched_users,
        unmatched_groups: unmatched_groups,
        missing_primary_group: missing_primary_group,
        discovered_at: Time.current
      ).freeze
    end

    private

    def scalar(entry, attribute, optional: false)
      values = Array(entry[attribute])

      return nil if optional && values.empty?

      unless values.length == 1 &&
             values.first.is_a?(String) &&
             !values.first.empty?
        raise DiscoveryError, "Invalid LDAP attribute: #{attribute}"
      end

      values.first
    end

    def decode_guid(raw)
      unless raw.bytesize == 16 &&
             raw.bytes.any?(&:positive?)
        raise DiscoveryError, "Invalid user GUID"
      end

      first, second, third = raw.unpack("Vvv")

      format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        raw.byteslice(8, 2).unpack1("H*"),
        raw.byteslice(10, 6).unpack1("H*")
      )
    end

    def decode_sid(raw)
      unless raw.bytesize >= 12
        raise DiscoveryError, "Invalid user SID"
      end

      revision = raw.getbyte(0)
      count = raw.getbyte(1)

      unless revision == 1 &&
             count.between?(1, 15) &&
             raw.bytesize == 8 + count * 4
        raise DiscoveryError, "Invalid user SID structure"
      end

      authority = raw.byteslice(2, 6).bytes.reduce(0) do |value, byte|
        (value << 8) | byte
      end

      subauthorities = raw.byteslice(8, count * 4).unpack("V*")

      [ "S", revision, authority, *subauthorities ].join("-")
    end
  end
end
