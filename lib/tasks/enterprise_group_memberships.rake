# frozen_string_literal: true

namespace :enterprise_group_memberships do
  desc "Discover and reconcile enterprise group memberships"

  task register: :environment do
    unless Rails.env.development?
      abort "This registration task is restricted to development"
    end

    forest = DirectoryForest.find_by!(name: "herga.net")

    domains = forest.directory_domains.order(:id).to_a

    unless domains.length == 4 &&
           domains.all?(&:discovery_ready?)
      abort "Registered domain scope is not ready"
    end

    resolver = ActiveDirectory::GroupMembershipResolution.new(
      forest: forest
    )

    batches = []

    totals = {
      groups: 0,
      direct: 0,
      primary: 0,
      created: 0,
      updated: 0,
      unchanged: 0
    }

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    puts "ENTERPRISE MEMBERSHIP COLLECTION"
    puts "-" * 60

    domains.each do |domain|
      puts
      puts "Domain: #{domain.dns_name}"

      connection = ActiveDirectory::DomainConnection.new(
        domain: domain
      )

      primary = ActiveDirectory::PrimaryGroupDiscovery.new(
        domain: domain,
        connection: connection
      ).call

      puts "User observations: #{primary.observed}"
      puts "Primary relationships: #{primary.count}"
      puts "Unmatched users: #{primary.unmatched_users}"
      puts "Unmatched groups: #{primary.unmatched_groups}"
      puts "Missing primaryGroupID: #{primary.missing_primary_group}"

      by_group = primary.relationships.group_by do |attributes|
        attributes.fetch(:directory_group_id)
      end

      groups = domain.directory_groups.active.order(:id).to_a

      groups.each_with_index do |group, index|
        direct = ActiveDirectory::GroupMembershipDiscovery.new(
          group: group,
          connection: connection
        ).call

        batches << {
          group: group,
          direct_result: direct,
          primary_relationships: by_group.fetch(group.id, []),
          primary_discovered_at: primary.discovered_at,
          resolver: resolver
        }

        puts [
          "Group #{index + 1}/#{groups.length}",
          group.sam_account_name,
          "direct=#{direct.count}",
          "primary=#{by_group.fetch(group.id, []).length}",
          "DC=#{direct.domain_controller}"
        ].join(" | ")
      end
    end

    puts
    puts "Collection completed. Beginning transactional registration."

    DirectoryGroupMembership.transaction do
      batches.each do |arguments|
        result = ActiveDirectory::GroupMembershipReconciliation.new(
          **arguments
        ).call

        totals[:groups] += 1

        %i[direct primary created updated unchanged].each do |key|
          totals[key] += result.public_send(key)
        end
      end

      expected = totals[:direct] + totals[:primary]

      actual = totals[:created] +
        totals[:updated] +
        totals[:unchanged]

      unless expected == actual
        raise "Membership reconciliation counter mismatch"
      end
    end

    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    puts
    puts "PERMANENT MEMBERSHIP REGISTRATION"
    puts "-" * 60

    totals.each do |key, value|
      puts "#{key.to_s.capitalize}: #{value}"
    end

    puts "Duration: #{elapsed.round(3)}s"
    puts "Missing classification: NOT PERFORMED"
    puts "Active Directory modifications: NONE"
    puts "Membership registration: COMMITTED"
  end
end
