module EnterpriseItsmHelper
  def itsm_priority_badge(priority)
    colour = {
      "P1" => "danger",
      "P2" => "warning text-dark",
      "P3" => "primary",
      "P4" => "secondary",
      "P5" => "light text-dark border"
    }.fetch(priority, "secondary")

    tag.span(priority, class: "badge bg-#{colour}")
  end

  def itsm_status_badge(status)
    colour = {
      "New" => "primary",
      "Assigned" => "info text-dark",
      "InProgress" => "warning text-dark",
      "Pending" => "secondary",
      "Resolved" => "success",
      "Closed" => "dark",
      "Cancelled" => "secondary"
    }.fetch(status, "secondary")

    tag.span(
      status == "InProgress" ? "In Progress" : status,
      class: "badge bg-#{colour}"
    )
  end

  def itsm_time(value)
    value ? l(value, format: "%d %b %Y %H:%M") : "Not recorded"
  end
end
