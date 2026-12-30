# frozen_string_literal: true

class CmdbGovernanceController < ApplicationController
  before_action -> { require_portal_permission(:infrastructure_manage) }

  rescue_from ActiveRecord::RecordInvalid,
              ArgumentError,
              ActionController::ParameterMissing,
              Cmdb::CiGovernance::GovernanceConflict,
              Cmdb::BusinessServiceGovernance::GovernanceConflict,
              Cmdb::DependencyGovernance::GovernanceConflict,
              with: :governance_rejected

  rescue_from ActiveRecord::RecordNotFound,
              with: :governance_not_found

  before_action :validate_record_identifier,
                only: %i[
                  update_item transition_item reclassify_item
                  update_service transition_service decide_dependency
                ]

  rescue_from Cmdb::GovernanceAuthorization::AccessDenied,
              with: :governance_denied

  def register
    item = ci_governance.register!(
      name: params.require(:name),
      classification: params.require(:classification),
      rationale: params.require(:rationale),
      attributes: ci_attributes
    )

    redirect_to enterprise_cmdb_item_path(item),
                notice: "Configuration item registered.",
                status: :see_other
  end

  def update_item
    @return_path = enterprise_cmdb_item_path(params[:id])

    ci_governance.update!(
      ci_id: params[:id],
      attributes: ci_attributes,
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Configuration item governance updated.",
                status: :see_other
  end

  def transition_item
    @return_path = enterprise_cmdb_item_path(params[:id])

    ci_governance.transition!(
      ci_id: params[:id],
      status: params.require(:status),
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Lifecycle decision processed.",
                status: :see_other
  end

  def reclassify_item
    @return_path = enterprise_cmdb_item_path(params[:id])

    ci_governance.reclassify!(
      ci_id: params[:id],
      classification: params.require(:classification),
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Classification decision processed.",
                status: :see_other
  end

  def update_service
    @return_path = enterprise_cmdb_service_path(params[:id])

    service_governance.update!(
      service_id: params[:id],
      attributes: service_attributes,
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Business service governance updated.",
                status: :see_other
  end

  def transition_service
    @return_path = enterprise_cmdb_service_path(params[:id])

    service_governance.transition!(
      service_id: params[:id],
      status: params.require(:status),
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Business service lifecycle decision processed.",
                status: :see_other
  end

  def decide_dependency
    dependency = CmdbServiceDependency.find(params[:id])

    @return_path = enterprise_cmdb_service_path(
      dependency.cmdb_business_service_id
    )

    Cmdb::DependencyGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    ).decide!(
      dependency_id: dependency.id,
      decision: params.require(:decision),
      dependency_type: params[:dependency_type],
      rationale: params.require(:rationale)
    )

    redirect_to @return_path,
                notice: "Dependency governance decision processed.",
                status: :see_other
  end

  def reconcile
    result = Cmdb::ReconciliationStarter.call(
      trigger: "Manual",
      force: false
    )

    redirect_to enterprise_cmdb_reconciliation_path,
                notice: "Reconciliation request: #{result[:status]}",
                status: :see_other
  end

  private

  def ci_governance
    Cmdb::CiGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def service_governance
    Cmdb::BusinessServiceGovernance.new(
      actor: current_user,
      roles: current_portal_roles
    )
  end

  def ci_attributes
    params.permit(
      :owner, :support_group, :criticality,
      :environment, :location, :description
    ).to_h.symbolize_keys
  end

  def service_attributes
    attributes = params.permit(
      :name, :description, :business_owner,
      :technical_owner, :support_group, :criticality,
      :recovery_time_minutes, :recovery_point_minutes
    ).to_h.symbolize_keys

    %i[recovery_time_minutes recovery_point_minutes].each do |key|
      next unless attributes.key?(key)

      value = attributes[key].to_s.strip

      if value.blank?
        attributes[key] = nil
      elsif value.match?(/\A[0-9]{1,9}\z/)
        attributes[key] = value.to_i
      else
        raise ArgumentError, "Invalid recovery objective"
      end
    end

    attributes
  end

  def governance_rejected(error)
    Rails.logger.warn(
      "[CMDB Governance] Request rejected: #{error.class.name}"
    )

    redirect_to @return_path || enterprise_cmdb_path,
                alert: "Governance request rejected. Review the supplied values and lifecycle requirements.",
                status: :see_other
  end

  def validate_record_identifier
    identifier = params[:id].to_s

    unless identifier.match?(/\A[1-9][0-9]{0,18}\z/) &&
           identifier.to_i <= 9_223_372_036_854_775_807
      head :not_found
    end
  end

  def governance_not_found
    head :not_found
  end

  def governance_denied
    head :forbidden
  end
end
