module Cmdb
  class RelationshipSummary
    def self.call
      relationships = CmdbRelationship.active

      connected_ids = (
        relationships.distinct.pluck(:source_ci_id) +
        relationships.distinct.pluck(:target_ci_id)
      ).uniq

      total = CmdbConfigurationItem.count

      {
        configuration_items: total,
        active_relationships: relationships.count,
        connected_configuration_items: connected_ids.size,
        disconnected_configuration_items:
          total - connected_ids.size,
        relationship_types: relationships.joins(
          :cmdb_relationship_type
        ).group(
          "cmdb_relationship_types.code"
        ).count,
        relationship_sources: relationships.group(
          :source_system
        ).count,
        coverage_percentage:
          total.zero? ? 0.0 :
            (connected_ids.size * 100.0 / total).round(2)
      }
    end

    def self.print_result(result)
      puts "ENTERPRISE RELATIONSHIP RECONCILIATION"
      puts "-" * 60

      result.each do |key, value|
        next if %i[
          exceptions
          families
          discovery_statistics
        ].include?(key)

        puts "#{key}: #{value}"
      end

      puts
      puts "RELATIONSHIP FAMILIES"

      result.fetch(:families).sort.each do |family, count|
        puts "#{family}: #{count}"
      end

      puts
      puts "DISCOVERY STATISTICS"

      result.fetch(:discovery_statistics).sort.each do |key, count|
        puts "#{key}: #{count}"
      end

      puts
      puts "UNRESOLVED OR DEFERRED EVIDENCE"

      exceptions = result.fetch(:exceptions)

      exceptions.group_by do |entry|
        [ entry.fetch(:reason), entry.fetch(:rule) ]
      end.sort.each do |(reason, rule), entries|
        puts "#{reason} | #{rule}: #{entries.size}"
      end

      puts "Total unresolved evidence: #{exceptions.size}"

      puts
      puts "Automatic relationship retirement: DISABLED"
      puts "Automatic relationship deletion: DISABLED"
    end
  end
end
