# frozen_string_literal: true

require "net/ldap"
require "set"

module ActiveDirectory
  class GroupMembershipDiscovery
    class DiscoveryError < StandardError; end

    MAX_RANGES = 1_000
    MAX_MEMBERS = 1_000_000

    Result = Struct.new(
      :group_id,
      :domain_id,
      :member_dns,
      :domain_controller,
      :discovered_at,
      keyword_init: true
    ) do
      def count
        member_dns.length
      end
    end

    def initialize(group:, connection: nil)
      unless group.is_a?(DirectoryGroup) && group.persisted?
        raise DiscoveryError, "A persisted directory group is required"
      end

      @group = group
      @connection = connection ||
        DomainConnection.new(domain: group.directory_domain)
    end

    def call
      @group.reload

      unless @group.active? &&
             @group.directory_domain.discovery_ready?
        raise DiscoveryError, "Group is not eligible for discovery"
      end

      unless @connection.domain_name.casecmp?(
        @group.directory_domain.dns_name
      )
        raise DiscoveryError, "Connection domain mismatch"
      end

      @connection.consistent_search_sequence do |reader, hostname|
        members = collect_members(reader)

        Result.new(
          group_id: @group.id,
          domain_id: @group.directory_domain_id,
          member_dns: members.freeze,
          domain_controller: hostname,
          discovered_at: Time.current
        ).freeze
      end
    end

    private

    def collect_members(reader)
      members = []
      seen = Set.new
      offset = 0
      initial_usn = nil

      MAX_RANGES.times do
        requested = "member;range=#{offset}-*"

        entries = reader.call(
          filter: Net::LDAP::Filter.eq("objectClass", "group"),
          attributes: [
            "objectGUID",
            "distinguishedName",
            "uSNChanged",
            requested
          ],
          base: @group.distinguished_name,
          scope: Net::LDAP::SearchScope_BaseObject
        )

        unless entries.length == 1
          raise DiscoveryError, "Group object could not be verified"
        end

        entry = entries.first
        validate_group_identity!(entry)

        usn = Array(entry[:usnchanged])

        unless usn.length == 1 &&
               usn.first.to_s.match?(/\A[0-9]+\z/)
          raise DiscoveryError, "Invalid group change sequence"
        end

        initial_usn ||= usn.first.to_s

        unless initial_usn == usn.first.to_s
          raise DiscoveryError, "Group changed during range retrieval"
        end

        names = entry.attribute_names.map(&:to_s)

        ranged = names.select do |name|
          name.downcase.start_with?("member;range=")
        end

        plain = names.find { |name| name.casecmp?("member") }

        if ranged.empty?
          unless offset.zero?
            raise DiscoveryError, "Missing continuation range"
          end

          values = plain ? Array(entry[plain.to_sym]) : []

          append_members!(members, seen, values)

          return members
        end

        unless ranged.length == 1
          raise DiscoveryError, "Multiple membership ranges returned"
        end

        if plain && Array(entry[plain.to_sym]).any?
          raise DiscoveryError, "Conflicting membership attributes"
        end

        name = ranged.first

        match = /\Amember;range=(\d+)-(\d+|\*)\z/i.match(name)

        unless match && Integer(match[1], 10) == offset
          raise DiscoveryError, "Unexpected membership range offset"
        end

        values = Array(entry[name.to_sym])

        append_members!(members, seen, values)

        return members if match[2] == "*"

        last = Integer(match[2], 10)

        unless last >= offset &&
               values.length == last - offset + 1
          raise DiscoveryError, "Incomplete membership range"
        end

        offset = last + 1

        if offset > MAX_MEMBERS
          raise DiscoveryError, "Membership limit exceeded"
        end
      end

      raise DiscoveryError, "Membership range limit exceeded"
    end

    def validate_group_identity!(entry)
      values = Array(entry[:objectguid])

      unless values.length == 1 &&
             values.first.is_a?(String) &&
             values.first.bytesize == 16
        raise DiscoveryError, "Invalid group GUID"
      end

      raw = values.first
      first, second, third = raw.unpack("Vvv")

      guid = format(
        "%08x-%04x-%04x-%s-%s",
        first,
        second,
        third,
        raw.byteslice(8, 2).unpack1("H*"),
        raw.byteslice(10, 6).unpack1("H*")
      )

      unless guid.casecmp?(@group.ad_object_guid)
        raise DiscoveryError, "Group GUID mismatch"
      end

      dn = Array(entry[:distinguishedname])

      unless dn.length == 1 &&
             dn.first.to_s.casecmp?(@group.distinguished_name) &&
             entry.dn.to_s.casecmp?(@group.distinguished_name)
        raise DiscoveryError, "Group distinguished name mismatch"
      end
    end

    def append_members!(members, seen, values)
      values.each do |raw|
        unless raw.is_a?(String)
          raise DiscoveryError, "Invalid member value"
        end

        dn = raw.dup.force_encoding(Encoding::UTF_8)

        unless dn.valid_encoding? &&
               !dn.strip.empty? &&
               !dn.match?(/[\x00-\x1f\x7f]/)
          raise DiscoveryError, "Invalid member distinguished name"
        end

        unless seen.add?(dn.downcase)
          raise DiscoveryError, "Duplicate member observation"
        end

        members << dn.freeze

        if members.length > MAX_MEMBERS
          raise DiscoveryError, "Membership limit exceeded"
        end
      end
    end
  end
end
