namespace :enterprise_integration do
  desc "Validate enterprise integration relationship contracts"
  task contract: :environment do
    EnterpriseIntegration::OperationalContext.verify_contract!
    puts "Enterprise integration contract: VERIFIED"
  end

  desc "Generate read-only enterprise integration coverage"
  task coverage: :environment do
    connection = ActiveRecord::Base.connection

    unless Rails.env.development? &&
           connection.select_value("SELECT current_database()") ==
             "herga_portal_development" &&
           connection.select_value("SELECT current_user") ==
             "herga_portal_runtime"
      abort "Unexpected operational database identity"
    end

    connection.transaction do
      connection.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
      connection.execute("SET LOCAL statement_timeout = '30s'")

      report = EnterpriseIntegration::Coverage.call

      puts JSON.pretty_generate(report)
    end
  end
end
