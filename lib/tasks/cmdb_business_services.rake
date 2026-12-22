namespace :cmdb do
  desc "Install proposed enterprise business service catalogue"
  task install_business_services: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = Cmdb::BusinessServiceCatalogue.install!

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Preview service dependency candidates"
  task service_dependency_preview: :environment do
    result = Cmdb::ServiceDependencyMapper.call(
      dry_run: true
    )

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Register inactive service dependency candidates"
  task map_service_dependencies: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = Cmdb::ServiceDependencyMapper.call(
      dry_run: false
    )

    result.each do |key, value|
      puts "#{key}: #{value}"
    end
  end

  desc "Display business service coverage and governance"
  task business_service_inventory: :environment do
    result = Cmdb::BusinessServiceSummary.call

    Cmdb::BusinessServiceSummary.print_result(result)
  end

  desc "Display pending service dependency candidates"
  task service_dependency_candidates: :environment do
    scope = CmdbServiceDependency.where(
      status: "Inactive"
    ).where(
      "metadata ->> 'review_state' = ?",
      "PendingReview"
    ).includes(
      :cmdb_business_service,
      :cmdb_configuration_item
    )

    if ENV["SERVICE"].present?
      service = CmdbBusinessService.find_by!(
        service_identifier: ENV.fetch("SERVICE")
      )

      scope = scope.where(
        cmdb_business_service: service
      )
    end

    scope.order(:id).limit(100).each do |dependency|
      puts [
        dependency.id,
        dependency.cmdb_business_service.service_identifier,
        dependency.cmdb_configuration_item_id,
        dependency.cmdb_configuration_item.name,
        dependency.dependency_type,
        dependency.status
      ].join(" | ")
    end

    puts
    puts "Total matching candidates: #{scope.count}"
    puts "Displayed candidates: #{[ scope.count, 100 ].min}"
  end

  desc "Approve an individually reviewed service dependency"
  task approve_service_dependency: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    dependency = Cmdb::ServiceDependencyGovernance.approve!(
      dependency_id: ENV.fetch("DEPENDENCY_ID"),
      dependency_type: ENV.fetch("DEPENDENCY_TYPE"),
      reviewer: ENV.fetch("REVIEWER"),
      rationale: ENV.fetch("RATIONALE")
    )

    puts "Dependency ID: #{dependency.id}"
    puts "Dependency type: #{dependency.dependency_type}"
    puts "Status: #{dependency.status}"
    puts "Review state: Approved"
  end

  desc "Analyse potential enterprise service impact"
  task impact_analysis: :environment do
    result = Cmdb::ImpactAnalysis.call(
      ci_id: ENV.fetch("CI_ID"),
      depth: ENV.fetch("DEPTH", "5"),
      include_candidates: ENV["INCLUDE_CANDIDATES"] == "YES"
    )

    result.except(
      :affected_ci_ids,
      :approved_service_exposures,
      :candidate_service_exposures
    ).each do |key, value|
      puts "#{key}: #{value}"
    end

    [
      :approved_service_exposures,
      :candidate_service_exposures
    ].each do |category|
      puts
      puts category.to_s.upcase

      entries = result.fetch(category)

      entries.each do |entry|
        puts [
          entry.fetch(:service_identifier),
          entry.fetch(:service_name),
          entry.fetch(:criticality),
          "Dependencies=#{entry.fetch(:dependency_count)}",
          "Distance=#{entry.fetch(:nearest_dependency_distance)}"
        ].join(" | ")
      end

      puts "Total services: #{entries.size}"
    end
  end

  desc "Assess dependency cycles and disconnected configuration items"
  task graph_assurance: :environment do
    result = Cmdb::GraphAssurance.call

    result.except(
      :disconnected_ci_ids,
      :cycle_components
    ).each do |key, value|
      puts "#{key}: #{value}"
    end

    puts
    puts "CYCLIC DEPENDENCY COMPONENTS"

    result.fetch(:cycle_components).first(20).each do |component|
      puts component.join(" -> ")
    end

    puts
    puts "DISCONNECTED CI CLASSIFICATIONS"

    CmdbConfigurationItem.where(
      id: result.fetch(:disconnected_ci_ids)
    ).joins(
      :cmdb_ci_type
    ).group(
      "cmdb_ci_types.code"
    ).count.sort.each do |code, count|
      puts "#{code}: #{count}"
    end
  end
end
