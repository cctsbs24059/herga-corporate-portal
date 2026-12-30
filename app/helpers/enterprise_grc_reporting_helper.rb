module EnterpriseGrcReportingHelper
  def grc_report_value(value)
    value.nil? ? "N/A" : value.is_a?(Hash) ? value.map { |k, v| "#{k}: #{v}" }.join(", ") : value.to_s
  end
end
