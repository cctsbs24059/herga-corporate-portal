# frozen_string_literal: true

module DirectoryUsers
  class DashboardStatistics
    def call
      distribution = DirectoryUser.group(:account_enabled).count

      enabled = distribution.fetch(true, 0)
      disabled = distribution.fetch(false, 0)
      unknown = distribution.fetch(nil, 0)

      {
        total: enabled + disabled + unknown,
        enabled: enabled,
        disabled: disabled,
        unknown: unknown,
        registered_domains: DirectoryDomain.count,
        portal_users: User.count
      }.freeze
    end

    def domain_population
      domains = DirectoryDomain.order(:dns_name, :id)
                               .pluck(:id, :dns_name)

      distribution = DirectoryUser.group(
        :directory_domain_id,
        :account_enabled
      ).count

      registered_names = domains.map do |_, name|
        name.downcase
      end

      domains.map do |domain_id, domain_name|
        enabled = distribution.fetch([ domain_id, true ], 0)
        disabled = distribution.fetch([ domain_id, false ], 0)
        unknown = distribution.fetch([ domain_id, nil ], 0)

        total = enabled + disabled + unknown

        dns_depth = registered_names.count do |candidate|
          domain_name.downcase.end_with?(".#{candidate}")
        end

        hierarchy_label =
          case dns_depth
          when 0
            "Top-level registered DNS domain"
          when 1
            "Child DNS domain"
          else
            "Nested child DNS domain"
          end

        {
          domain_id: domain_id,
          domain_name: domain_name.dup.freeze,
          dns_depth: dns_depth,
          hierarchy_label: hierarchy_label.freeze,
          total: total,
          enabled: enabled,
          disabled: disabled,
          unknown: unknown,
          enabled_percentage: percentage(enabled, total),
          disabled_percentage: percentage(disabled, total),
          unknown_percentage: percentage(unknown, total)
        }.freeze
      end.freeze
    end

    def security_posture
      query = DirectoryUsers::InventoryQuery.new

      {
        attributes: query.security_statistics,
        account_types: query.account_type_statistics
      }.freeze
    end

    def lifecycle_statistics
      distribution = DirectoryUser.group(:status).count

      {
        active: distribution.fetch("Active", 0),
        missing: distribution.fetch("Missing", 0),
        retired: distribution.fetch("Retired", 0)
      }.freeze
    end

    def discovery_execution_statistics
      runs = DirectoryDiscoveryRun.where(
        discovery_type: "Users"
      )

      distribution = runs.group(:status).count

      statuses = DirectoryDiscoveryRun::STATUSES.to_h do |status|
        [ status, distribution.fetch(status, 0) ]
      end.freeze

      total = statuses.values.sum

      active = statuses.fetch("Pending") +
               statuses.fetch("Running")

      terminal = total - active

      successful = statuses.fetch("Successful")

      latest_runs = runs
        .includes(:directory_domain)
        .order(created_at: :desc, id: :desc)
        .limit(10)
        .to_a

      latest_by_domain = runs
        .select(
          "DISTINCT ON (directory_domain_id) directory_discovery_runs.*"
        )
        .where.not(directory_domain_id: nil)
        .order(
          :directory_domain_id,
          created_at: :desc,
          id: :desc
        )
        .includes(:directory_domain)
        .index_by(&:directory_domain_id)

      domains = DirectoryDomain.order(:dns_name, :id).map do |domain|
        latest = latest_by_domain[domain.id]

        {
          domain_id: domain.id,
          domain_name: domain.dns_name,
          latest_run: latest && execution_summary(latest)
        }.freeze
      end.freeze

      {
        total: total,
        statuses: statuses,
        active: active,
        terminal: terminal,
        success_rate: terminal.zero? ? nil :
          percentage(successful, terminal),
        users_observed: runs.sum(:users_discovered),
        objects_created: runs.sum(:objects_created),
        objects_updated: runs.sum(:objects_updated),
        objects_unchanged: runs.sum(:objects_unchanged),
        objects_failed: runs.sum(:objects_failed),
        event_count: DirectoryDiscoveryEvent.where(
          directory_discovery_run_id: runs.select(:id)
        ).count,
        domains_covered: domains.count {
          |domain| domain.fetch(:latest_run).present?
        },
        registered_domains: domains.size,
        recent_runs: latest_runs.map {
          |run| execution_summary(run)
        }.freeze,
        domains: domains
      }.freeze
    end

    private

    def execution_summary(run)
      {
        id: run.id,
        domain_id: run.directory_domain_id,
        domain_name: run.directory_domain&.dns_name,
        status: run.status,
        trigger_type: run.trigger_type,
        users_discovered: run.users_discovered,
        objects_created: run.objects_created,
        objects_updated: run.objects_updated,
        objects_unchanged: run.objects_unchanged,
        objects_failed: run.objects_failed,
        created_at: run.created_at,
        started_at: run.started_at,
        completed_at: run.completed_at
      }.freeze
    end

    def percentage(count, total)
      return 0.0 if total.zero?

      count * 100.0 / total
    end
  end
end
