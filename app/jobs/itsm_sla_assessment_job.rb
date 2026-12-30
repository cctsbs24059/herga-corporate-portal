class ItsmSlaAssessmentJob < ApplicationJob
  queue_as :default

  def perform
    return unless Rails.env.development?
    return unless ENV["HERGA_ITSM_SLA_ASSESSMENT"] == "true"

    Itsm::SlaAssessment.call
  end
end
