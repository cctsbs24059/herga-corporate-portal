namespace :enterprise_monitoring do
  desc "Generate read-only enterprise operational correlation"
  task correlate: :environment do
    require "json"

    report = EnterpriseMonitoring::EnterpriseCorrelation.new.call

    puts JSON.pretty_generate(report)
  end
end
