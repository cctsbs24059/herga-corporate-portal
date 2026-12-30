# frozen_string_literal: true

require "net/ldap"
require "set"

module ActiveDirectory
  class ComputerDiscovery
    COMPUTER_ATTRIBUTES = %w[
      objectGUID
      objectSid
      objectClass
      cn
      sAMAccountName
      dNSHostName
      distinguishedName
      description
      operatingSystem
      operatingSystemVersion
      operatingSystemServicePack
      userAccountControl
      lastLogonTimestamp
      pwdLastSet
      whenCreated
      whenChanged
    ].freeze

    class DiscoveryError < StandardError; end

    Result = Struct.new(
      :domain_id,
      :domain_name,
      :entries,
      :discovered_at,
      :duration_seconds,
      keyword_init: true
    ) do
      def count
        entries.length
      end

      def empty?
        entries.empty?
      end

      def normalisation_warning_count
        entries.sum do |entry|
          entry.fetch(:normalisation_warnings, []).length
        end
      end

      def computers_with_warnings
        entries.select do |entry|
          entry.fetch(:normalisation_warnings, []).any?
        end
      end

      def population_completeness_verified?
        false
      end
    end

    def initialize(domain:, connection: nil)
      unless domain.is_a?(DirectoryDomain) && domain.persisted?
        raise DiscoveryError, "A registered directory domain is required"
      end

      @domain = domain

      @connection = connection ||
        DomainConnection.new(domain: domain)
    end

    def call
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      @domain.reload

      unless @domain.discovery_ready?
        raise DiscoveryError, "Directory discovery is not enabled"
      end

      unless @connection.domain_name == @domain.dns_name.downcase
        raise DiscoveryError, "Directory connection domain mismatch"
      end

      filter =
        Net::LDAP::Filter.eq("objectCategory", "computer") &
        Net::LDAP::Filter.eq("objectClass", "computer")

      entries = @connection.search(
        filter: filter,
        attributes: COMPUTER_ATTRIBUTES,
        scope: Net::LDAP::SearchScope_WholeSubtree,
        size: 0
      )

      unless entries.is_a?(Array)
        raise DiscoveryError, "Invalid computer search result"
      end

      identities = {
        ad_object_guid: Set.new,
        ad_object_sid: Set.new,
        ad_computer_account_name: Set.new,
        distinguished_name: Set.new,
        fqdn: Set.new
      }

      computers = entries.map do |entry|
        validate_object_class!(entry)

        computer = ComputerAttributeNormalisation.new(
          entry: entry
        ).call

        validate_domain_boundary!(entry, computer)

        identities.each do |attribute, seen|
          value = computer.fetch(attribute)

          next if value.nil?

          unless seen.add?(value.downcase)
            raise DiscoveryError,
                  "Duplicate computer identity: #{attribute}"
          end
        end

        computer
      end

      duration =
        Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at

      Result.new(
        domain_id: @domain.id,
        domain_name: @domain.dns_name,
        entries: computers.freeze,
        discovered_at: Time.current,
        duration_seconds: duration.round(3)
      ).freeze
    end

    private

    def validate_object_class!(entry)
      classes = Array(entry[:objectclass]).map do |value|
        value.to_s.downcase
      end

      unless classes.include?("computer")
        raise DiscoveryError, "Unexpected directory object class"
      end
    end

    def validate_domain_boundary!(entry, computer)
      dn = computer.fetch(:distinguished_name)

      unless dn.casecmp?(entry.dn.to_s)
        raise DiscoveryError, "Computer distinguished name mismatch"
      end

      base = @connection.base_dn

      unless dn.downcase.end_with?(",#{base.downcase}")
        raise DiscoveryError, "Computer outside registered domain"
      end

      prefix = dn[0, dn.length - base.length - 1]

      if prefix.match?(/(?:\A|,)\s*DC\s*=/i)
        raise DiscoveryError, "Computer belongs to another naming context"
      end

      unless prefix.match?(/\ACN=/i)
        raise DiscoveryError, "Unexpected computer distinguished name"
      end

      account_name = computer.fetch(:ad_computer_account_name)

      unless account_name.end_with?("$") &&
             !account_name.match?(/[[:cntrl:]]/)
        raise DiscoveryError, "Invalid computer account name"
      end
    end
  end
end
