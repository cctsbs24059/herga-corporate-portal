namespace :itsm do
  desc "Assess existing SLA commitments in development"
  task assess_slas: :environment do
    abort "Development environment required" unless Rails.env.development?

    puts JSON.pretty_generate(Itsm::SlaAssessment.call)
  end

  desc "Display service desk operational inventory"
  task service_desk_inventory: :environment do
    puts "Tickets: #{ItsmTicket.count}"
    puts "Assignment groups: #{ItsmAssignmentGroup.count}"
    puts "Active groups: #{ItsmAssignmentGroup.active.count}"
    puts "Active memberships: #{ItsmGroupMembership.active.count}"
    puts "SLA policies: #{ItsmSlaPolicy.count}"
    puts "Active SLA policies: #{ItsmSlaPolicy.active.count}"
    puts "SLA measurements: #{ItsmSlaMeasurement.count}"
    puts "Administrative events: #{ItsmAdministrationEvent.count}"
  end
end
