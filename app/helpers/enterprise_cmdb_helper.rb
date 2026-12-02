module EnterpriseCmdbHelper
  def cmdb_status_badge(status)
    colour = case status.to_s
             when "Active", "Successful", "Healthy", "Approved"
               "success"
             when "Failed", "Critical", "Error"
               "danger"
             when "Partial", "Warning", "Planned", "PendingReview"
               "warning"
             else
               "secondary"
             end

    content_tag(:span, status.to_s, class: "badge bg-#{colour}")
  end

  def cmdb_value(value)
    value.present? ? value : "Not assigned"
  end
end
