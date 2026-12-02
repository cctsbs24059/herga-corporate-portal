module Cmdb
  class ReconciliationSummary
    def self.call(result)
      puts
      puts "ENTERPRISE CMDB RECONCILIATION"
      puts "-" * 60

      puts "Execution mode: #{result[:dry_run] ? 'DRY RUN' : 'LIVE'}"

      result.fetch(:systems).each do |system|
        puts
        puts "Source system: #{system.fetch(:source_system)}"
        puts "Status: #{system.fetch(:status)}"

        %i[
          records_examined
          records_created
          records_updated
          records_unchanged
          records_skipped
          records_failed
          references_created
          merged_source_records
        ].each do |key|
          puts "#{key}: #{system.fetch(key)}"
        end
      end

      puts
      puts "CONSOLIDATED RECONCILIATION SUMMARY"

      result.each do |key, value|
        next if key == :systems
        next if key == :dry_run

        puts "#{key}: #{value}"
      end

      puts
      puts "Automatic CI retirement: DISABLED"
      puts "Automatic CI deletion: DISABLED"
      puts "Source inventory mutation: NOT PERFORMED"

      puts(
        result[:dry_run] ?
          "Transaction outcome: ROLLED BACK" :
          "Transaction outcome: COMMITTED"
      )
    end
  end
end
