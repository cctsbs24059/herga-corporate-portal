namespace :cmdb do
  desc "Preview enterprise CI relationship discovery"
  task relationship_preview: :environment do
    result = Cmdb::RelationshipReconciler.call(
      dry_run: true
    )

    Cmdb::RelationshipSummary.print_result(result)
  end

  desc "Persist discovered enterprise CI relationships"
  task reconcile_relationships: :environment do
    abort "Explicit APPLY=YES required" unless
      ENV["APPLY"] == "YES"

    result = Cmdb::RelationshipReconciler.call(
      dry_run: false
    )

    Cmdb::RelationshipSummary.print_result(result)
  end

  desc "Display enterprise relationship coverage"
  task relationship_inventory: :environment do
    result = Cmdb::RelationshipSummary.call

    puts "ENTERPRISE RELATIONSHIP INVENTORY"
    puts "-" * 60

    result.each do |key, value|
      if value.is_a?(Hash)
        puts
        puts key.to_s.upcase

        value.sort.each do |name, count|
          puts "#{name}: #{count}"
        end
      else
        puts "#{key}: #{value}"
      end
    end
  end

  desc "Display unresolved relationship evidence"
  task relationship_exceptions: :environment do
    result = Cmdb::RelationshipDiscovery.call

    exceptions = result.exceptions

    exceptions.first(100).each do |entry|
      puts [
        entry.fetch(:source_record_type),
        entry.fetch(:source_record_id),
        entry.fetch(:reason),
        entry.fetch(:rule)
      ].join(" | ")
    end

    puts
    puts "Total unresolved evidence: #{exceptions.size}"
    puts "Displayed evidence: #{[ exceptions.size, 100 ].min}"
  end

  desc "Traverse the enterprise CI dependency graph"
  task dependency_graph: :environment do
    abort "CI_ID required" if ENV["CI_ID"].blank?

    result = Cmdb::DependencyGraph.call(
      ci_id: ENV.fetch("CI_ID"),
      direction: ENV.fetch("DIRECTION", "downstream"),
      depth: ENV.fetch("DEPTH", "3"),
      dependency_only: ENV["ALL_RELATIONSHIPS"] != "YES"
    )

    result.except(:nodes).each do |key, value|
      puts "#{key}: #{value}"
    end

    items = CmdbConfigurationItem.where(
      id: result.fetch(:nodes).map do |node|
        node.fetch(:ci_id)
      end
    ).index_by(&:id)

    result.fetch(:nodes).each do |node|
      item = items.fetch(node.fetch(:ci_id))

      puts [
        "Depth #{node.fetch(:depth)}",
        item.id,
        item.name,
        node.fetch(:relationship_type)
      ].join(" | ")
    end
  end
end
