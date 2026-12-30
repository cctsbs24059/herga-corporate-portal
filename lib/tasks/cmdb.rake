namespace :cmdb do
  desc "Install the enterprise CMDB classification catalogues"
  task install_catalogue: :environment do
    result = Cmdb::Catalogue.install!

    puts "CI classifications: #{result.fetch(:ci_types)}"

    puts "Relationship classifications: " \
         "#{result.fetch(:relationship_types)}"

    puts "CMDB classification catalogue installed"
  end

  desc "Display the enterprise CMDB inventory"
  task inventory: :environment do
    puts "ENTERPRISE CMDB INVENTORY"
    puts "-" * 60

    models = [
      CmdbCiType,
      CmdbConfigurationItem,
      CmdbSourceReference,
      CmdbRelationshipType,
      CmdbRelationship,
      CmdbBusinessService,
      CmdbServiceDependency,
      CmdbLifecycleEvent,
      CmdbReconciliationRun,
      CmdbReconciliationEvent
    ]

    models.each do |model|
      puts "#{model.name}: #{model.count}"
    end

    puts
    puts "CI CLASSIFICATION CATEGORIES"

    CmdbCiType.group(:category).count.sort.each do |category, count|
      puts "#{category}: #{count}"
    end
  end

  desc "Display potential discovery sources without reconciliation"
  task source_inventory: :environment do
    puts "CMDB DISCOVERY SOURCE INVENTORY"
    puts "-" * 60

    total = 0

    CmdbSourceReference::SOURCE_RECORD_TYPES.each do |system, types|
      puts
      puts system

      types.each do |name|
        count = name.constantize.count
        total += count

        puts "  #{name}: #{count}"
      end
    end

    puts
    puts "Potential source records: #{total}"
    puts "Automatic reconciliation: NOT EXECUTED"
  end
end
