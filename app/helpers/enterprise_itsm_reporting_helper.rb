module EnterpriseItsmReportingHelper
  def reporting_metric(value, suffix: nil)
    return "Not available" if value.nil?

    "#{value}#{suffix}"
  end

  def reporting_ticket_path(ticket)
    case ticket.ticket_type
    when "Incident"
      enterprise_itsm_incident_path(ticket)
    when "ServiceRequest"
      enterprise_service_request_path(ticket)
    when "Problem"
      "/enterprise_itsm/problems/#{ticket.id}"
    else
      service_desk_queues_path
    end
  end
end
