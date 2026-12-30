# frozen_string_literal: true

module EnterpriseDirectoryUsersHelper
  def enterprise_directory_account_badge(user)
    case user.account_enabled
    when true
      [ "Enabled", "bg-success" ]
    when false
      [ "Disabled", "bg-danger" ]
    else
      [ "Unknown", "bg-secondary" ]
    end
  end

  def enterprise_directory_lifecycle_badge(status)
    case status
    when "Active"
      "bg-success"
    when "Missing"
      "bg-warning text-dark"
    when "Retired"
      "bg-secondary"
    else
      "bg-secondary"
    end
  end

  def enterprise_directory_discovery_badge(status)
    case status
    when "Successful"
      "bg-success"
    when "Pending"
      "bg-secondary"
    when "Running"
      "bg-primary"
    when "Partial"
      "bg-warning text-dark"
    when "Failed"
      "bg-danger"
    else
      "bg-secondary"
    end
  end

  def enterprise_directory_timestamp(value)
    return "Not recorded" if value.blank?

    value.in_time_zone.strftime("%d %b %Y %H:%M %Z")
  end

  def enterprise_directory_display_value(value)
    value.presence || "Not recorded"
  end
end
