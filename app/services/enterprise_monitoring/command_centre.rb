module EnterpriseMonitoring
  class CommandCentre
    STORAGE_WARNING = 85.0
    STORAGE_CRITICAL = 95.0
    RESOURCE_WARNING = 80.0
    RESOURCE_CRITICAL = 95.0

    def initialize(now: Time.current)
      @now = now
    end

    def call
      estate = EstateAnalytics.new(now: @now).call

      performance = PerformanceAnalytics.new(
        now: @now,
        window_days: 7
      ).call

      exceptions = []

      estate.fetch(:evidence).each do |row|
        next if row[:current]

        exceptions << exception(
          row,
          category: "Evidence freshness",
          severity: "Attention",
          subject: row[:platform],
          detail: "#{row[:freshness]} evidence",
          recommendation: "Obtain refreshed authenticated evidence",
          priority: 1
        )
      end

      estate.fetch(:storage).each do |row|
        value = row[:utilisation]
        next if value.nil? || value < STORAGE_WARNING

        critical = value >= STORAGE_CRITICAL

        severity = critical ? "Critical" : "Warning"

        exceptions << exception(
          row,
          category: "Storage capacity",
          severity: severity,
          subject: row[:volume],
          detail: "#{value.round(2)}% utilised",
          recommendation: "Review available capacity and growth",
          priority: critical ? 0 : 2
        )
      end

      estate.fetch(:resources).each do |row|
        value = row[:value]
        next if value.nil? || value < RESOURCE_WARNING

        critical = value >= RESOURCE_CRITICAL

        exceptions << exception(
          row,
          category: "Resource utilisation",
          severity: critical ? "Critical" : "Warning",
          subject: row[:resource],
          detail: "#{value.round(2)}% utilised",
          recommendation: "Investigate resource consumption",
          priority: critical ? 0 : 2
        )
      end

      estate.fetch(:services).each do |row|
        next unless row[:running] == false

        exceptions << exception(
          row,
          category: "Service state",
          severity: "Investigate",
          subject: row[:service],
          detail: "Last observed not running",
          recommendation: "Confirm expected service state and operational role",
          priority: 3
        )
      end

      estate.fetch(:duplicate_vm_identities).each do |row|
        exceptions << {
          target_id: nil,
          ci_id: nil,
          name: row.fetch(:hosts).join(", "),
          platform: "HyperV",
          category: "Virtual machine identity",
          severity: "Investigate",
          subject: row.fetch(:vm_id),
          detail: "#{row.fetch(:instance_count)} observed instances",
          recommendation: "Reconcile replication and workload ownership",
          observed_at: nil,
          evidence_state: "Multiple host observations",
          current: false,
          priority: 3
        }
      end

      exceptions.sort_by! do |row|
        [
          row[:priority],
          row[:current] ? 0 : 1,
          row[:name].to_s,
          row[:subject].to_s
        ]
      end

      configuration_items = estate.fetch(:evidence)
        .group_by { |row| row.fetch(:ci_id) }
        .map do |ci_id, rows|

        related = exceptions.select do |row|
          row[:ci_id] == ci_id
        end

        {
          ci_id: ci_id,
          name: rows.first.fetch(:name),
          platforms: rows.map { |row| row[:platform] }.uniq.sort,
          monitoring_targets: rows.size,
          current_targets: rows.count { |row| row[:current] },
          latest_observed_at: rows.filter_map {
            |row| row[:observed_at]
          }.max,
          exception_count: related.size,
          current_critical: related.count do |row|
            row[:current] && row[:severity] == "Critical"
          end,
          historical_critical: related.count do |row|
            !row[:current] && row[:severity] == "Critical"
          end
        }
      end.sort_by do |row|
        [
          -row[:current_critical],
          -row[:historical_critical],
          -row[:exception_count],
          row[:name]
        ]
      end

      {
        generated_at: @now,
        estate: estate.fetch(:summary),
        performance: performance.fetch(:summary),
        exceptions: exceptions,
        configuration_items: configuration_items,
        summary: {
          configuration_items: configuration_items.size,
          monitoring_targets: estate.fetch(:summary)
            .fetch(:microsoft_targets),
          current_targets: estate.fetch(:summary)
            .fetch(:current_targets),
          exception_count: exceptions.size,
          current_critical: exceptions.count do |row|
            row[:current] && row[:severity] == "Critical"
          end,
          historical_critical: exceptions.count do |row|
            !row[:current] && row[:severity] == "Critical"
          end,
          evidence_exceptions: exceptions.count do |row|
            row[:category] == "Evidence freshness"
          end,
          automatic_incident_creation: false,
          operational_mode: "Read-only intelligence"
        }
      }
    end

    private

    def exception(row, category:, severity:, subject:,
                  detail:, recommendation:, priority:)
      {
        target_id: row[:target_id],
        ci_id: row[:ci_id],
        name: row[:name],
        platform: row[:platform],
        category: category,
        severity: severity,
        subject: subject,
        detail: detail,
        recommendation: recommendation,
        observed_at: row[:observed_at],
        evidence_state: row[:current] ?
          "Current observation" : row[:freshness],
        current: row[:current] == true,
        priority: priority
      }
    end
  end
end
