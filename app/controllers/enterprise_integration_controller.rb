# frozen_string_literal: true

class EnterpriseIntegrationController < ApplicationController
  before_action -> {
    require_portal_permission(:infrastructure_read)
  }

  before_action :require_portal_administrator

  def index
    response.headers["Cache-Control"] = "no-store"

    @dashboard = EnterpriseIntegration::ReadSnapshot.call do
      dashboard = EnterpriseIntegration::Dashboard.call.merge(
        impact_readiness: EnterpriseIntegration::ImpactReadiness.call
      )

      dashboard.merge(
        executive_intelligence:
          EnterpriseIntegration::ExecutiveIntelligence.call(
            dashboard: dashboard
          )
      )
    end
  end

  def context
    response.headers["Cache-Control"] = "no-store"

    @context = EnterpriseIntegration::ReadSnapshot.call do
      result = EnterpriseIntegration::Dashboard.context(
        params[:kind].to_s,
        params[:record_id].to_s
      )
      ci_id = result.dig(:configuration_item, :id)
      result.merge(
        impact_assessment: ci_id ?
          EnterpriseIntegration::ImpactAssessment.call(root_id: ci_id) : nil
      )
    end
  rescue ActiveRecord::RecordNotFound
    redirect_to enterprise_integration_path,
      alert: "The requested integration record was not found."
  rescue ArgumentError
    redirect_to enterprise_integration_path,
      alert: "Invalid integration context request."
  end
end
