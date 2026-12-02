# frozen_string_literal: true

class EnterpriseInfrastructureController < ApplicationController
  before_action -> { require_portal_permission(:infrastructure_read) }

  PER_PAGE = 25

  DATASETS = {
    "services" => {
      model: "InfrastructureServiceInstance",
      title: "Enterprise Service Inventory",
      type_column: nil
    },
    "topology" => {
      model: "InfrastructureTopologyResource",
      title: "Virtualisation and Infrastructure Topology",
      type_column: "resource_type"
    },
    "configurations" => {
      model: "InfrastructureConfigurationResource",
      title: "Enterprise Service Configuration Inventory",
      type_column: "resource_type"
    }
  }.freeze

  RUN_DATASETS = {
    "services" => "InfrastructureServiceDiscoveryRun",
    "topology" => "InfrastructureTopologyRun",
    "configurations" => "InfrastructureConfigurationRun"
  }.freeze

  def index
    @summary = InfrastructureServices::ManagementSummary.new.call
    @coverage = InfrastructureServices::DiscoveryCoverage.new.call
  end

  def inventory
    configure_dataset

    @query = params[:q].to_s.strip.first(100)
    @resource_type = params[:resource_type].to_s.first(100)
    @service_code = params[:service_code].to_s.first(100)
    @asset_id = params[:asset_id].to_s

    records = @model.includes(:infrastructure_asset)

    if @dataset == "services"
      records = records.includes(:infrastructure_service_type)
      @service_types = InfrastructureServiceType.order(:name)

      if @service_code.present?
        type = InfrastructureServiceType.find_by(code: @service_code)
        records = type ? records.where(
          infrastructure_service_type_id: type.id
        ) : records.none
      end
    else
      @resource_types = @model.distinct.order(:resource_type)
        .pluck(:resource_type)

      if @resource_type.present?
        records = records.where(resource_type: @resource_type)
      end
    end

    if @asset_id.present?
      records = records.where(
        infrastructure_asset_id: identifier(@asset_id)
      )
    end

    if @query.present?
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"
      table = @model.table_name

      records = records.joins(:infrastructure_asset).where(
        "#{table}.name ILIKE :q OR " \
        "infrastructure_assets.hostname ILIKE :q OR " \
        "infrastructure_assets.fqdn ILIKE :q",
        q: pattern
      )
    end

    @records = records.order(:name, :id)
      .paginate(page: bounded_page, per_page: PER_PAGE)
  end

  def show
    configure_dataset

    @record = @model.find(identifier(params[:id]))
    @asset = @record.infrastructure_asset

    @properties =
      if @record.respond_to?(:properties)
        @record.properties
      else
        @record.metadata
      end

    @properties = {} unless @properties.is_a?(Hash)
    @properties = InfrastructureServices::PropertySanitizer.call(@properties)
  end

  def asset
    @asset = InfrastructureAsset.find(identifier(params[:id]))

    @service_counts = InfrastructureServiceInstance
      .where(infrastructure_asset_id: @asset.id)
      .group(:infrastructure_service_type_id).count

    @service_types = InfrastructureServiceType
      .where(id: @service_counts.keys).order(:name)

    @topology_counts = InfrastructureTopologyResource
      .where(infrastructure_asset_id: @asset.id)
      .group(:resource_type).count

    @configuration_counts = InfrastructureConfigurationResource
      .where(infrastructure_asset_id: @asset.id)
      .group(:resource_type).count
  end

  def discovery
    @dataset = params[:dataset].presence || "services"

    model_name = RUN_DATASETS.fetch(@dataset) do
      raise ActiveRecord::RecordNotFound
    end

    @status = params[:status].to_s

    records = model_name.constantize.all

    if %w[Successful Partial Failed Pending Running].include?(@status)
      records = records.where(status: @status)
    end

    @runs = records.order(created_at: :desc, id: :desc)
      .paginate(page: bounded_page, per_page: PER_PAGE)
  end

  private

  def configure_dataset
    @dataset = params[:dataset].to_s

    @definition = DATASETS.fetch(@dataset) do
      raise ActiveRecord::RecordNotFound
    end

    @model = @definition.fetch(:model).constantize
    @title = @definition.fetch(:title)
  end

  def identifier(value)
    value = value.to_s

    unless value.match?(/\A[1-9][0-9]{0,18}\z/) &&
           value.to_i <= 9_223_372_036_854_775_807
      raise ActiveRecord::RecordNotFound
    end

    value.to_i
  end

  def bounded_page
    value = params[:page].to_s

    return 1 unless value.match?(/\A[0-9]{1,6}\z/)

    [[value.to_i, 1].max, 10_000].min
  end
end
