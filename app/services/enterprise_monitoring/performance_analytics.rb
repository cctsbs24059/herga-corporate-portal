module EnterpriseMonitoring
  class PerformanceAnalytics
    PROFILES = %w[
      WINDOWS-ENTERPRISE
      HYPERV-ENTERPRISE
    ].freeze

    METRICS = {
      "cpu.utilisation" => {
        label: "CPU utilisation",
        threshold: 80.0
      },
      "memory.utilisation" => {
        label: "Memory utilisation",
        threshold: 80.0
      },
      "disk.utilisation" => {
        label: "Storage utilisation",
        threshold: 85.0
      },
      "vm.cpu.utilisation" => {
        label: "Virtual machine CPU utilisation",
        threshold: 80.0
      }
    }.freeze

    WINDOWS = [ 1, 7, 30 ].freeze

    COLLECTION_INTERVAL = 300
    COMPLIANCE_OBJECTIVE = 99.0
    MINIMUM_COVERAGE = 95.0
    MINIMUM_FORECAST_OBSERVATIONS = 24
    MINIMUM_FORECAST_SPAN = 7.days
    FORECAST_WINDOW_DAYS = 30

    def initialize(now: Time.current, window_days: 7)
      @now = now
      @window_days = Integer(window_days)

      unless WINDOWS.include?(@window_days)
        raise ArgumentError, "Unsupported measurement window"
      end

      @start = @now - @window_days.days
    end

    def call
      targets = EnterpriseMonitoringTarget
        .includes(
          :enterprise_monitoring_profile,
          :cmdb_configuration_item
        )
        .where(active: true)
        .select do |target|
          profile = target.enterprise_monitoring_profile

          profile.active? && PROFILES.include?(profile.code)
        end

      measurements = []
      coverage = []
      forecasts = []

      targets.each do |target|
        profile = target.enterprise_monitoring_profile

        name = target.cmdb_configuration_item.name

        platform = profile.code == "WINDOWS-ENTERPRISE" ?
          "Windows" : "HyperV"

        base = {
          target_id: target.id,
          name: name,
          platform: platform
        }

        executions = EnterpriseCollectionExecution
          .includes(:enterprise_monitoring_collector)
          .where(enterprise_monitoring_target_id: target.id)
          .where(observed_at: @start...@now)
          .order(:observed_at, :id)
          .to_a

        slots = executions.map do |execution|
          slot_for(execution.observed_at)
        end.uniq

        expected_slots = (
          (@now - @start) / COLLECTION_INTERVAL
        ).ceil

        coverage_percentage = percentage(
          slots.size,
          expected_slots
        )

        coverage << base.merge(
          executions: executions.size,
          observed_slots: slots.size,
          expected_slots: expected_slots,
          coverage_percentage: coverage_percentage,
          classification: coverage_percentage >= MINIMUM_COVERAGE ?
            "Sufficient" : "Insufficient evidence"
        )

        execution_keys = executions.to_h do |execution|
          [
            [
              execution.enterprise_monitoring_collector.code,
              execution.execution_id
            ],
            execution.source_sha256
          ]
        end

        samples = EnterpriseTelemetrySample.where(
          enterprise_monitoring_target_id: target.id,
          platform: platform,
          metric_name: METRICS.keys,
          observed_at: @start...@now
        ).order(:observed_at, :id).to_a.select do |sample|
          execution_keys[
            [ sample.collector_code, sample.execution_id ]
          ] == sample.source_sha256
        end

        groups = samples.group_by do |sample|
          [ sample.metric_name, sample.dimension.to_s ]
        end

        groups.each do |identity, observations|
          metric_name, dimension = identity
          definition = METRICS.fetch(metric_name)

          valid = observations.select do |sample|
            sample.unit == "percent" &&
              sample.metric_value.to_f.finite? &&
              sample.metric_value.to_f.between?(0, 100)
          end

          next if valid.empty?

          # Retain one latest observation per measurement slot.
          points = valid.group_by do |sample|
            slot_for(sample.observed_at)
          end.values.map do |group|
            group.max_by { |sample| [ sample.observed_at, sample.id ] }
          end.sort_by(&:observed_at)

          values = points.map { |sample| sample.metric_value.to_f }

          compliant = values.count do |value|
            value < definition.fetch(:threshold)
          end

          observed_compliance = percentage(compliant, values.size)

          metric_coverage = percentage(points.size, expected_slots)

          classification = if metric_coverage < MINIMUM_COVERAGE
            "Insufficient evidence"
          elsif observed_compliance >= COMPLIANCE_OBJECTIVE
            "Observed objective met"
          else
            "Observed objective not met"
          end

          measurements << base.merge(
            metric: metric_name,
            label: definition.fetch(:label),
            dimension: dimension,
            threshold: definition.fetch(:threshold),
            observation_count: values.size,
            minimum: values.min,
            maximum: values.max,
            average: values.sum / values.size,
            p95: self.class.percentile(values, 95),
            latest: values.last,
            latest_at: points.last.observed_at,
            observed_compliance: observed_compliance,
            coverage_percentage: metric_coverage,
            classification: classification,
            history: points.last(100).map do |sample|
              {
                observed_at: sample.observed_at,
                value: sample.metric_value.to_f
              }
            end
          )
        end
      end

      forecasts = targets.flat_map do |target|
        forecast_target(target)
      end

      {
        generated_at: @now,
        forecast_window_days: FORECAST_WINDOW_DAYS,
        window_days: @window_days,
        window_start: @start,
        window_end: @now,
        collection_interval_seconds: COLLECTION_INTERVAL,
        compliance_objective: COMPLIANCE_OBJECTIVE,
        minimum_coverage: MINIMUM_COVERAGE,
        coverage: coverage,
        measurements: measurements,
        forecasts: forecasts,
        summary: {
          targets: targets.size,
          sufficient_coverage_targets: coverage.count do |row|
            row[:classification] == "Sufficient"
          end,
          measurement_series: measurements.size,
          sufficient_measurement_series: measurements.count do |row|
            row[:classification] != "Insufficient evidence"
          end,
          forecast_ready_series: forecasts.count do |row|
            row[:classification] == "Indicative forecast"
          end,
          contractual_sla_status: "Not established",
          service_availability_status: "Not established"
        }
      }
    end

    def self.percentile(values, percentile)
      return nil if values.empty?

      sorted = values.sort

      rank = (
        percentile.to_f / 100 * sorted.size
      ).ceil.clamp(1, sorted.size)

      sorted[rank - 1]
    end

    def self.forecast(points)
      ordered = points.sort_by(&:first)

      result = {
        observations: ordered.size,
        classification: "Insufficient history",
        daily_growth: nil,
        days_to_critical: nil,
        days_to_full: nil
      }

      return result if ordered.size < MINIMUM_FORECAST_OBSERVATIONS

      span = ordered.last.first - ordered.first.first

      return result if span < MINIMUM_FORECAST_SPAN

      origin = ordered.first.first

      xs = ordered.map do |time, _value|
        (time - origin) / 86_400.0
      end

      ys = ordered.map(&:last)

      mean_x = xs.sum / xs.size
      mean_y = ys.sum / ys.size

      denominator = xs.sum { |x| (x - mean_x)**2 }

      return result if denominator.zero?

      numerator = xs.zip(ys).sum do |x, y|
        (x - mean_x) * (y - mean_y)
      end

      slope = numerator / denominator

      result[:daily_growth] = slope

      latest = ys.last

      if latest >= 95.0
        result[:classification] = "Critical threshold already reached"
        result[:days_to_critical] = 0.0
        result[:days_to_full] = 0.0 if latest >= 100.0
        return result
      end

      if slope <= 0
        result[:classification] = "No positive growth trend"
        return result
      end

      result.merge(
        classification: "Indicative forecast",
        days_to_critical: [ (95.0 - latest) / slope, 0 ].max,
        days_to_full: [ (100.0 - latest) / slope, 0 ].max
      )
    end

    private

    def forecast_target(target)
      profile = target.enterprise_monitoring_profile

      return [] unless profile.code == "WINDOWS-ENTERPRISE"

      forecast_start = @now - FORECAST_WINDOW_DAYS.days

      executions = EnterpriseCollectionExecution
        .includes(:enterprise_monitoring_collector)
        .where(enterprise_monitoring_target_id: target.id)
        .where(observed_at: forecast_start...@now)
        .to_a

      execution_keys = executions.to_h do |execution|
        [
          [
            execution.enterprise_monitoring_collector.code,
            execution.execution_id
          ],
          execution.source_sha256
        ]
      end

      samples = EnterpriseTelemetrySample.where(
        enterprise_monitoring_target_id: target.id,
        platform: "Windows",
        metric_name: "disk.utilisation",
        unit: "percent",
        observed_at: forecast_start...@now
      ).order(:observed_at, :id).to_a.select do |sample|
        execution_keys[
          [ sample.collector_code, sample.execution_id ]
        ] == sample.source_sha256 &&
          sample.metric_value.to_f.finite? &&
          sample.metric_value.to_f.between?(0, 100)
      end

      samples.group_by { |sample| sample.dimension.to_s }.map do |dimension, observations|
        points = observations.group_by do |sample|
          ((sample.observed_at - forecast_start) /
            COLLECTION_INTERVAL).floor
        end.values.map do |group|
          group.max_by { |sample| [ sample.observed_at, sample.id ] }
        end.sort_by(&:observed_at)

        {
          target_id: target.id,
          name: target.cmdb_configuration_item.name,
          platform: "Windows",
          dimension: dimension,
          forecast_window_days: FORECAST_WINDOW_DAYS,
          latest_at: points.last&.observed_at
        }.merge(
          self.class.forecast(
            points.map do |sample|
              [ sample.observed_at, sample.metric_value.to_f ]
            end
          )
        )
      end
    end

    def slot_for(time)
      ((time - @start) / COLLECTION_INTERVAL).floor
    end

    def percentage(numerator, denominator)
      return 0.0 if denominator.zero?

      (100.0 * numerator / denominator).clamp(0, 100)
    end
  end
end
