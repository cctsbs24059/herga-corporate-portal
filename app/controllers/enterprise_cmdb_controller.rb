# frozen_string_literal: true

class EnterpriseCmdbController < ApplicationController
  before_action -> { require_portal_permission(:infrastructure_read) }

  before_action :validate_record_identifier,
                only: %i[item service graph impact]

  rescue_from ActiveRecord::RecordNotFound,
              with: :record_not_found

  PAGE_SIZE = 25
  MAX_PAGE = 10_000

  def index
    @metrics = {
      "Configuration Items" => CmdbConfigurationItem.count,
      "Source References" => CmdbSourceReference.count,
      "CI Classifications" => CmdbCiType.active.count,
      "Active Relationships" => CmdbRelationship.active.count,
      "Business Services" => CmdbBusinessService.count,
      "Pending Dependencies" => CmdbServiceDependency
        .where(status: "Inactive")
        .where("metadata ->> 'review_state' = ?", "PendingReview").count,
      "Reconciliation Runs" => CmdbReconciliationRun.count,
      "Governance Events" => CmdbGovernanceEvent.count
    }

    @classifications = CmdbConfigurationItem
      .joins(:cmdb_ci_type)
      .group("cmdb_ci_types.category")
      .count

    @lifecycle = CmdbConfigurationItem.group(:status).count
    @criticality = CmdbConfigurationItem.group(:criticality).count
    @health = Cmdb::ReconciliationHealth.call
  end

  def items
    scope = CmdbConfigurationItem.includes(:cmdb_ci_type)

    @query = params[:q].to_s.strip.first(200)
    @status = params[:status].to_s
    @classification = params[:classification].to_s

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"
      scope = scope.where(
        "cmdb_configuration_items.name ILIKE :q OR " \
        "cmdb_configuration_items.fqdn ILIKE :q OR " \
        "cmdb_configuration_items.ci_identifier ILIKE :q",
        q: pattern
      )
    end

    if @status.present?
      scope = scope.where(status: @status)
    end

    if @classification.present?
      scope = scope.joins(:cmdb_ci_type)
                   .where(cmdb_ci_types: { code: @classification })
    end

    @types = CmdbCiType.active.order(:category, :name)
    @items = paginate(scope.order(:name, :id))
  end

  def item
    @item = CmdbConfigurationItem.find(params[:id])
    @types = CmdbCiType.active.order(:category, :name)
    @references = @item.cmdb_source_references.order(:source_system, :id)

    @outgoing = @item.outgoing_relationships
      .includes(:target_ci, :cmdb_relationship_type)
      .order(:id).limit(100)

    @incoming = @item.incoming_relationships
      .includes(:source_ci, :cmdb_relationship_type)
      .order(:id).limit(100)

    @lifecycle_events = @item.cmdb_lifecycle_events
      .order(occurred_at: :desc).limit(50)

    @dependencies = @item.cmdb_service_dependencies
      .includes(:cmdb_business_service).order(:id).limit(100)
  end

  def services
    @services = CmdbBusinessService.order(:service_identifier)
  end

  def service
    @service = CmdbBusinessService.find(params[:id])
    @status = params[:status].to_s
    scope = @service.cmdb_service_dependencies
      .includes(cmdb_configuration_item: :cmdb_ci_type)

    scope = scope.where(status: @status) if @status.present?

    @dependencies = paginate(scope.order(:id))
    @activation_gaps = Cmdb::BusinessServiceGovernance
      .activation_gaps(@service)
  end

  def relationships
    scope = CmdbRelationship.includes(
      :source_ci, :target_ci, :cmdb_relationship_type
    )

    @relationship_type = params[:relationship_type].to_s

    if @relationship_type.present?
      scope = scope.joins(:cmdb_relationship_type).where(
        cmdb_relationship_types: { code: @relationship_type }
      )
    end

    @relationship_types = CmdbRelationshipType.active.order(:name)
    @relationships = paginate(scope.order(:id))
  end

  def graph
    @item = CmdbConfigurationItem.find(params[:id])
    @direction = params[:direction] == "upstream" ? "upstream" : "downstream"
    @depth = bounded_depth
    @all_relationships = params[:all_relationships] == "1"

    @graph = Cmdb::DependencyGraph.call(
      ci_id: @item.id,
      direction: @direction,
      depth: @depth,
      dependency_only: !@all_relationships
    )

    ids = @graph[:nodes].flat_map do |node|
      [ node[:ci_id], node[:reached_from_ci_id] ]
    end

    @graph_items = CmdbConfigurationItem.where(id: ids)
      .includes(:cmdb_ci_type).index_by(&:id)
  end

  def impact
    @item = CmdbConfigurationItem.find(params[:id])
    @depth = bounded_depth
    @include_candidates = params[:include_candidates] == "1"

    @impact = Cmdb::ImpactAnalysis.call(
      ci_id: @item.id,
      depth: @depth,
      include_candidates: @include_candidates
    )

    @affected_items = CmdbConfigurationItem
      .where(id: @impact[:affected_ci_ids])
      .includes(:cmdb_ci_type).order(:name)
  end

  def reconciliation
    @health = Cmdb::ReconciliationHealth.call
    @runs = paginate(CmdbReconciliationRun.order(id: :desc))
  end

  def audit
    scope = CmdbGovernanceEvent.includes(:actor)
    @subject_type = params[:subject_type].to_s

    if CmdbGovernanceEvent::SUBJECT_TYPES.include?(@subject_type)
      scope = scope.where(subject_type: @subject_type)
    end

    @events = paginate(scope.order(occurred_at: :desc, id: :desc))
  end

  def register
    @types = CmdbCiType.active.order(:category, :name)
    require_portal_permission(:infrastructure_manage)
  end

  private

  def validate_record_identifier
    identifier = params[:id].to_s

    unless identifier.match?(/\A[1-9][0-9]{0,18}\z/) &&
           identifier.to_i <= 9_223_372_036_854_775_807
      head :not_found
    end
  end

  def record_not_found
    head :not_found
  end

  def paginate(scope)
    @total_records = scope.count
    @page = params[:page].to_s.to_i.clamp(1, MAX_PAGE)
    @total_pages = [ (@total_records.to_f / PAGE_SIZE).ceil, 1 ].max
    @page = [ @page, @total_pages ].min

    scope.offset((@page - 1) * PAGE_SIZE).limit(PAGE_SIZE)
  end

  def bounded_depth
    return 5 if params[:depth].blank?

    params[:depth].to_s.to_i.clamp(1, 10)
  end
end
