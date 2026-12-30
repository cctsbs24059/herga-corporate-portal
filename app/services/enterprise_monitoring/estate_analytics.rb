module EnterpriseMonitoring
  class EstateAnalytics
    STORAGE_WARNING = 85.0
    STORAGE_CRITICAL = 95.0

    RESOURCE_WARNING = 80.0
    RESOURCE_CRITICAL = 95.0

    MICROSOFT_PROFILES = %w[
      WINDOWS-ENTERPRISE
      HYPERV-ENTERPRISE
    ].freeze

    def initialize(now: Time.current)
      @now = now
    end

    def call
      freshness = EnterpriseMonitoring::TelemetryFreshness.new.call

      classifications = Array(freshness.fetch(:targets))

      targets = EnterpriseMonitoringTarget
        .includes(:enterprise_monitoring_profile)
        .where(active: true)
        .select do |target|
          profile = target.enterprise_monitoring_profile

          profile.active? &&
            MICROSOFT_PROFILES.include?(profile.code)
        end

      windows = []
      hyperv = []
      storage = []
      services = []
      vm_instances = []
      resources = []
      history = []
      evidence = []

      targets.each do |target|
        profile = target.enterprise_monitoring_profile

        classification = classifications.find do |entry|
          entry[:target_id] == target.id
        end || {}

        name = classification[:configuration_item_name].presence ||
          "CI #{target.cmdb_configuration_item_id}"

        platform = profile.code == "WINDOWS-ENTERPRISE" ?
          "Windows" : "HyperV"

        base = {
          target_id: target.id,
          ci_id: target.cmdb_configuration_item_id,
          name: name,
          platform: platform,
          freshness: classification[:classification] || "Missing"
        }

        execution = EnterpriseCollectionExecution
          .where(enterprise_monitoring_target_id: target.id)
          .where("observed_at <= ?", @now)
          .order(observed_at: :desc, id: :desc)
          .first

        samples = if execution
          collector = execution.enterprise_monitoring_collector

          EnterpriseTelemetrySample.where(
            enterprise_monitoring_target_id: target.id,
            collector_code: collector.code,
            execution_id: execution.execution_id,
            platform: platform
          ).to_a
        else
          []
        end

        current = base[:freshness] == "Current" &&
          execution.present? &&
          execution.observed_at >=
            @now - profile.maximum_age_seconds.seconds

        base = base.merge(
          observed_at: execution&.observed_at,
          current: current,
          sample_count: samples.size
        )

        evidence << base

        history << base.merge(
          execution_count: EnterpriseCollectionExecution.where(
            enterprise_monitoring_target_id: target.id
          ).count
        )

        if platform == "Windows"
          cpu = metric(samples, "cpu.utilisation")
          memory = metric(samples, "memory.utilisation")
          uptime = metric(samples, "system.uptime")

          windows << base.merge(
            cpu: cpu,
            memory: memory,
            uptime: uptime
          )

          {
            "CPU" => cpu,
            "Memory" => memory
          }.each do |label, value|
            resources << base.merge(
              resource: label,
              value: value,
              severity: severity(
                value,
                current,
                RESOURCE_WARNING,
                RESOURCE_CRITICAL
              )
            )
          end

          samples.select do |sample|
            sample.metric_name == "disk.utilisation"
          end.each do |sample|
            value = sample.metric_value.to_f

            storage << base.merge(
              volume: sample.dimension,
              utilisation: value,
              free_bytes: metric(
                samples,
                "disk.free_bytes",
                sample.dimension
              ),
              severity: severity(
                value,
                current,
                STORAGE_WARNING,
                STORAGE_CRITICAL
              )
            )
          end

          samples.select do |sample|
            sample.metric_name == "service.running"
          end.each do |sample|
            running = sample.metric_value.to_f == 1.0

            services << base.merge(
              service: sample.dimension,
              running: running,
              state: if !current
                "Historical"
                     elsif running
                "Running"
                     else
                "Not running"
                     end
            )
          end

        else
          reported_count = metric(samples, "vm.count")

          host_vms = samples.select do |sample|
            sample.metric_name == "vm.running"
          end.map do |sample|
            vm_id = sample.dimension.to_s.downcase

            base.merge(
              vm_id: vm_id,
              running: sample.metric_value.to_f == 1.0,
              cpu: metric(
                samples,
                "vm.cpu.utilisation",
                sample.dimension
              ),
              memory_bytes: metric(
                samples,
                "vm.memory_bytes",
                sample.dimension
              )
            )
          end

          vm_instances.concat(host_vms)

          hyperv << base.merge(
            reported_vm_count: reported_count,
            observed_vm_count: host_vms.size,
            running_vm_count: host_vms.count { |vm| vm[:running] },
            not_running_vm_count: host_vms.count { |vm| !vm[:running] }
          )
        end
      end

      grouped_vms = vm_instances.reject do |vm|
        vm[:vm_id].blank?
      end.group_by { |vm| vm[:vm_id] }

      duplicates = grouped_vms.filter_map do |vm_id, instances|
        next unless instances.map { |vm| vm[:target_id] }.uniq.size > 1

        {
          vm_id: vm_id,
          hosts: instances.map { |vm| vm[:name] }.uniq.sort,
          instance_count: instances.size,
          running_instances: instances.count { |vm| vm[:running] }
        }
      end

      {
        generated_at: @now,
        windows: windows.sort_by { |row| row[:name] },
        hyperv: hyperv.sort_by { |row| row[:name] },
        storage: storage.sort_by { |row| -row[:utilisation] },
        services: services.sort_by { |row| [ row[:name], row[:service] ] },
        resources: resources,
        vm_instances: vm_instances,
        duplicate_vm_identities: duplicates,
        history: history,
        evidence: evidence,
        summary: {
          windows_targets: windows.size,
          hyperv_targets: hyperv.size,
          microsoft_targets: targets.size,
          current_targets: evidence.count { |row| row[:current] },
          vm_instances: vm_instances.size,
          unique_observed_vm_ids: grouped_vms.size,
          running_vm_instances: vm_instances.count { |vm| vm[:running] },
          duplicate_vm_ids: duplicates.size,
          current_critical_volumes: storage.count do |row|
            row[:severity] == "Critical"
          end,
          historical_critical_volumes: storage.count do |row|
            !row[:current] &&
              row[:utilisation] >= STORAGE_CRITICAL
          end
        }
      }
    end

    private

    def metric(samples, name, dimension = "")
      sample = samples.find do |entry|
        entry.metric_name == name &&
          entry.dimension.to_s == dimension.to_s
      end

      sample&.metric_value&.to_f
    end

    def severity(value, current, warning, critical)
      return "Unknown" if value.nil?
      return "Historical" unless current
      return "Critical" if value >= critical
      return "Warning" if value >= warning

      "Normal"
    end
  end
end
