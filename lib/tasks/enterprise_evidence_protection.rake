# frozen_string_literal: true

namespace :enterprise_evidence_protection do
  desc "Display the governed evidence reconstruction contract"
  task :contract do
    require "json"

    require_relative "../herga/database_security/evidence_provisioner"

    provisioner =
      Herga::DatabaseSecurity::EvidenceProvisioner

    puts JSON.pretty_generate(
      protected_tables: provisioner::TABLES,
      protection_function: provisioner::FUNCTION_NAME,
      protection_trigger: provisioner::TRIGGER_NAME,
      operational_execution_authorised: false,
      automatic_startup_execution: false,
      disposable_reconstruction_only: true
    )
  end
end
