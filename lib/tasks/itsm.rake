namespace :itsm do
  desc "Install proposed ITSM reference catalogue"
  task install_catalogue: :environment do
    puts JSON.pretty_generate(Itsm::Catalogue.install!)
  end

  desc "Display ITSM foundation inventory"
  task inventory: :environment do
    %w[
      ItsmTicket ItsmIncident ItsmServiceRequest ItsmProblem
      ItsmKnownError ItsmCategory ItsmAssignmentGroup
      ItsmGroupMembership ItsmTicketAssignment ItsmTicketComment
      ItsmTicketEvent ItsmTicketCi ItsmTicketRelationship
      ItsmServiceCatalogueItem ItsmSlaPolicy ItsmSlaMeasurement
    ].each do |name|
      puts "#{name}: #{name.constantize.count}"
    end
  end
end
