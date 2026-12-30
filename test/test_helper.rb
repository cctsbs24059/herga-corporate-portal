# HERGA fail-closed test environment protection.
if ENV.key?("RAILS_ENV") && ENV["RAILS_ENV"] != "test"
  abort "HERGA test safety: RAILS_ENV must be test"
end

if ENV.key?("RACK_ENV") && ENV["RACK_ENV"] != "test"
  abort "HERGA test safety: RACK_ENV must be test"
end

ENV["RAILS_ENV"] = "test"
ENV["RACK_ENV"] = "test"

require_relative "../config/environment"

# Verify configuration and actual PostgreSQL session identity
# before Rails test schema maintenance.
HergaTestDatabaseGuard.verify!
HergaTestDatabaseGuard.verify_connections!

require_relative "../config/herga_test_schema_freshness"
HergaTestSchemaFreshness.verify!

require "rails/test_help"
require_relative "support/herga_fixture_integrity"
HergaFixtureIntegrity.install!

module ActiveSupport
  class TestCase
    # Controlled serial execution. Explicit concurrency tests
    # remain responsible for their own threads and transactions.
    parallelize(workers: 1)

    fixtures :all
  end
end
