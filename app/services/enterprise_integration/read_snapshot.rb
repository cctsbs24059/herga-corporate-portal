# frozen_string_literal: true

module EnterpriseIntegration
  class ReadSnapshot
    def self.call
      raise ArgumentError, "Reporting block required" unless block_given?

      ActiveRecord::Base.with_connection do |connection|
        if connection.transaction_open?
          raise "Integration reporting requires an independent transaction"
        end

        connection.transaction do
          connection.execute(
            "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY"
          )

          connection.execute(
            "SET LOCAL statement_timeout = '30s'"
          )

          unless connection.select_value(
            "SHOW transaction_read_only"
          ) == "on"
            raise "Database read-only reporting unavailable"
          end

          ActiveRecord::Base.while_preventing_writes do
            yield
          end
        end
      end
    end
  end
end
