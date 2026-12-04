module EnterpriseServiceDeskHelper
  def service_desk_ticket_path(ticket)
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

  def service_desk_sla_state(measurement, now: Time.current)
    if measurement.status == "Running"
      return "Overdue" if now > measurement.due_at

      if Itsm::SlaAssessment.warning?(measurement, now: now)
        return "Approaching breach"
      end
    end

    measurement.status
  end

  def service_desk_badge(value)
    colour = case value
             when "Met", "Active"
               "success"
             when "Breached", "Overdue", "P1"
               "danger"
             when "Approaching breach", "P2"
               "warning text-dark"
             when "Running"
               "primary"
             else
               "secondary"
             end

    content_tag(:span, value, class: "badge bg-#{colour}")
  end
end
