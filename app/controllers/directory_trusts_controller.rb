# frozen_string_literal: true

class DirectoryTrustsController < ApplicationController
  PER_PAGE = 25

  TRUST_DISCOVERY_TYPE = "Trusts".freeze

  DISCOVERY_HISTORY_LIMIT = 10

  MAX_DISCOVERY_IDENTIFIER = 9_223_372_036_854_775_807
  MAX_SEARCH_LENGTH = 200
  MAX_PAGE = 100_000
  MAX_IDENTIFIER = 9_223_372_036_854_775_807

  TARGET_REGISTRATION_TYPES = [
    "Registered",
    "Unregistered"
  ].freeze

  SECURITY_ATTRIBUTE_TYPES = [
    "Enabled",
    "Disabled",
    "Unknown"
  ].freeze

  SECURITY_ATTRIBUTE_VALUES = {
    "Enabled" => true,
    "Disabled" => false,
    "Unknown" => nil
  }.freeze

  SECURITY_ATTRIBUTES = %i[
    intra_forest
    transitive
    forest_transitive
    selective_authentication
    sid_filtering_enabled
  ].freeze

  TRUST_DIRECTIONS = [
    "Inbound",
    "Outbound",
    "Bidirectional",
    "Disabled",
    "Unknown"
  ].freeze

  TRUST_TYPES = [
    "Uplevel",
    "Downlevel",
    "MIT",
    "DCE",
    "Unknown"
  ].freeze

  TRUST_SCOPES = [
    "Intra-Forest",
    "Forest",
    "External",
    "Realm",
    "Unknown"
  ].freeze

  before_action -> {
    require_portal_permission(:directory_read)
  }

  before_action :require_trust_discovery_permission,
                only: [ :discover, :cancel_discovery ]

  before_action :set_directory_trust, only: [ :show ]

  before_action :load_directory_permissions

  # ==========================================================
  # TRUST INVENTORY
  # ==========================================================

  def index
    @heading = "Active Directory Trust Inventory"

    load_filters
    load_filter_options
    load_inventory_statistics

    load_discovery_management

    trusts = filtered_directory_trusts

    @filtered_trust_count = trusts.count

    @directory_trusts = trusts
      .includes(
        source_domain: :directory_forest,
        target_domain: :directory_forest
      )
      .ordered
      .paginate(
        page: @page,
        per_page: PER_PAGE
      )
  end

  # ==========================================================
  # TRUST PROFILE
  # ==========================================================

  def show
    @heading = @directory_trust.display_label

    @source_domain = @directory_trust.source_domain
    @source_forest = @source_domain.directory_forest

    @target_domain = @directory_trust.target_domain
    @target_forest = @target_domain&.directory_forest

    @source_domain_trust_count =
      DirectoryTrust.where(
        source_domain_id: @source_domain.id
      ).count

    @target_registered =
      @directory_trust.target_registered?

    @security_attributes = SECURITY_ATTRIBUTES.to_h do |attribute|
      [
        attribute,
        @directory_trust.public_send(attribute)
      ]
    end

    @unknown_security_attributes =
      @security_attributes.select do |_attribute, value|
        value.nil?
      end.keys

    @reciprocal_trust = find_reciprocal_trust

    @latest_trust_discovery_run =
      DirectoryDiscoveryRun.where(
        directory_domain_id: @source_domain.id,
        discovery_type: "Trusts"
      ).order(
        created_at: :desc,
        id: :desc
      ).first
  end


  # ==========================================================
  # MANUAL TRUST DISCOVERY
  # ==========================================================

  def discover
    domain_id = discovery_identifier(:directory_domain_id)

    unless domain_id
      return redirect_to(
        { action: :index },
        alert: "A valid directory domain is required.",
        status: :see_other
      )
    end

    domain = DirectoryDomain.find_by(id: domain_id)

    unless domain && domain.discovery_ready?
      return redirect_to(
        { action: :index },
        alert: "The selected domain is unavailable for discovery.",
        status: :see_other
      )
    end

    run = ActiveDirectory::DiscoveryRunStarter.new(
      domain: domain,
      initiated_by: current_user,
      trigger_type: "Manual",
      discovery_type: TRUST_DISCOVERY_TYPE
    ).call

    ActiveDirectory::DiscoveryJobSubmission.new(
      run_id: run.id,
      execution_token: run.execution_token
    ).call

    redirect_to(
      { action: :index },
      notice: "Trust discovery submitted successfully.",
      status: :see_other
    )

  rescue ActiveDirectory::DiscoveryRunStarter::ActiveRunError

    redirect_to(
      { action: :index },
      alert: "An active discovery already exists for this forest.",
      status: :see_other
    )

  rescue ActiveDirectory::DiscoveryRunStarter::StarterError => error

    Rails.logger.warn(
      "Trust discovery registration unsuccessful: #{error.class.name}"
    )

    redirect_to(
      { action: :index },
      alert: "Trust discovery could not be registered.",
      status: :see_other
    )

  rescue ActiveDirectory::DiscoveryJobSubmission::SubmissionError,
         ActiveRecord::RecordNotFound => error

    Rails.logger.warn(
      "Trust discovery submission unconfirmed: #{error.class.name}"
    )

    redirect_to(
      { action: :index },
      alert: "Trust discovery submission could not be confirmed. " \
             "Review the execution history before retrying.",
      status: :see_other
    )
  end

  # ==========================================================
  # TRUST DISCOVERY CANCELLATION
  # ==========================================================

  def cancel_discovery
    run_id = discovery_identifier(:run_id)

    unless run_id
      return redirect_to(
        { action: :index },
        alert: "A valid trust discovery run is required.",
        status: :see_other
      )
    end

    run = DirectoryDiscoveryRun
      .where(discovery_type: TRUST_DISCOVERY_TYPE)
      .where.not(directory_domain_id: nil)
      .find_by(id: run_id)

    unless run && (run.pending? || run.running?)
      return redirect_to(
        { action: :index },
        alert: "The trust discovery run cannot be cancelled.",
        status: :see_other
      )
    end

    ActiveDirectory::DiscoveryRunCancellation.new(
      run_id: run.id,
      execution_token: run.execution_token,
      actor: current_user
    ).call

    redirect_to(
      { action: :index },
      notice: "Trust discovery cancelled successfully.",
      status: :see_other
    )

  rescue ActiveDirectory::DiscoveryRunCancellation::CancellationError,
         ActiveRecord::RecordNotFound => error

    Rails.logger.warn(
      "Trust discovery cancellation unsuccessful: #{error.class.name}"
    )

    redirect_to(
      { action: :index },
      alert: "Trust discovery could not be cancelled.",
      status: :see_other
    )
  end

  private

  # ==========================================================
  # RECORD RESOLUTION
  # ==========================================================

  def set_directory_trust
    identifier = positive_identifier(:id)

    raise ActiveRecord::RecordNotFound unless identifier

    @directory_trust = DirectoryTrust
      .includes(
        source_domain: :directory_forest,
        target_domain: :directory_forest
      )
      .find(identifier)
  end

  def find_reciprocal_trust
    return nil unless @target_domain

    DirectoryTrust.find_by(
      source_domain_id: @target_domain.id,
      target_dns_name: @source_domain.dns_name
    )
  end

  # ==========================================================
  # FILTER PARAMETERS
  # ==========================================================

  def load_filters
    @q = scalar_parameter(:q)
           .strip
           .first(MAX_SEARCH_LENGTH)

    @forest_id =
      positive_identifier(:forest_id)

    @source_domain_id =
      positive_identifier(:source_domain_id)

    @target_domain_id =
      positive_identifier(:target_domain_id)

    @direction = allowed_parameter(
      :direction,
      TRUST_DIRECTIONS
    )

    @trust_type = allowed_parameter(
      :trust_type,
      TRUST_TYPES
    )

    @trust_scope = allowed_parameter(
      :trust_scope,
      TRUST_SCOPES
    )

    @status = allowed_parameter(
      :status,
      DirectoryTrust::STATUSES
    )

    @discovery_status = allowed_parameter(
      :discovery_status,
      DirectoryTrust::DISCOVERY_STATUSES
    )

    @target_registration = allowed_parameter(
      :target_registration,
      TARGET_REGISTRATION_TYPES
    )

    @security_filters = SECURITY_ATTRIBUTES.to_h do |attribute|
      [
        attribute,
        allowed_parameter(
          attribute,
          SECURITY_ATTRIBUTE_TYPES
        )
      ]
    end

    @intra_forest =
      @security_filters[:intra_forest]

    @transitive =
      @security_filters[:transitive]

    @forest_transitive =
      @security_filters[:forest_transitive]

    @selective_authentication =
      @security_filters[:selective_authentication]

    @sid_filtering_enabled =
      @security_filters[:sid_filtering_enabled]

    @page = [
      positive_identifier(:page) || 1,
      MAX_PAGE
    ].min
  end

  def scalar_parameter(name)
    value = params[name]

    value.is_a?(String) ? value : ""
  end

  def positive_identifier(name)
    value = scalar_parameter(name)

    return nil unless value.match?(
      /\A[1-9][0-9]{0,18}\z/
    )

    identifier = value.to_i

    return nil if identifier > MAX_IDENTIFIER

    identifier
  end

  def allowed_parameter(name, allowed_values)
    value = scalar_parameter(name)

    allowed_values.include?(value) ? value : nil
  end

  # ==========================================================
  # FILTER OPTIONS
  # ==========================================================

  def load_filter_options
    @forests = DirectoryForest.order(:name, :id)

    @source_domains = DirectoryDomain.order(
      :dns_name,
      :id
    )

    if @forest_id.present?
      @source_domains = @source_domains.where(
        directory_forest_id: @forest_id
      )
    end

    @target_domains = DirectoryDomain.order(
      :dns_name,
      :id
    )

    @directions = TRUST_DIRECTIONS

    @trust_types = TRUST_TYPES

    @trust_scopes = TRUST_SCOPES

    @statuses = DirectoryTrust::STATUSES

    @discovery_statuses =
      DirectoryTrust::DISCOVERY_STATUSES

    @target_registration_types =
      TARGET_REGISTRATION_TYPES

    @security_attribute_types =
      SECURITY_ATTRIBUTE_TYPES
  end

  # ==========================================================
  # INVENTORY STATISTICS
  # ==========================================================

  def load_inventory_statistics
    inventory = DirectoryTrust.all

    @total_trust_count = inventory.count

    @active_trust_count =
      inventory.active_trusts.count

    @inactive_trust_count =
      inventory.where(status: "Inactive").count

    @unconfirmed_trust_count =
      inventory.unconfirmed_trusts.count

    @retired_trust_count =
      inventory.where(status: "Retired").count

    @bidirectional_trust_count =
      inventory.bidirectional_trusts.count

    @inbound_trust_count =
      inventory.where(direction: "Inbound").count

    @outbound_trust_count =
      inventory.where(direction: "Outbound").count

    @disabled_trust_count =
      inventory.where(direction: "Disabled").count

    @unknown_direction_count =
      inventory.where(direction: "Unknown").count

    @intra_forest_trust_count =
      inventory.intra_forest_trusts.count

    @outside_forest_trust_count =
      inventory.outside_forest_trusts.count

    @forest_trust_count =
      inventory.where(trust_scope: "Forest").count

    @external_trust_count =
      inventory.where(trust_scope: "External").count

    @realm_trust_count =
      inventory.where(trust_scope: "Realm").count

    @unknown_scope_count =
      inventory.where(trust_scope: "Unknown").count

    @registered_target_count =
      inventory.registered_targets.count

    @unregistered_target_count =
      inventory.unregistered_targets.count

    @selective_authentication_enabled_count =
      inventory.where(
        selective_authentication: true
      ).count

    @selective_authentication_disabled_count =
      inventory.where(
        selective_authentication: false
      ).count

    @selective_authentication_unknown_count =
      inventory.where(
        selective_authentication: nil
      ).count

    @sid_filtering_enabled_count =
      inventory.where(
        sid_filtering_enabled: true
      ).count

    @sid_filtering_disabled_count =
      inventory.where(
        sid_filtering_enabled: false
      ).count

    @sid_filtering_unknown_count =
      inventory.where(
        sid_filtering_enabled: nil
      ).count

    @unknown_security_attribute_count =
      inventory.where(
        "intra_forest IS NULL OR " \
        "transitive IS NULL OR " \
        "forest_transitive IS NULL OR " \
        "selective_authentication IS NULL OR " \
        "sid_filtering_enabled IS NULL"
      ).count
  end

  # ==========================================================
  # INVENTORY FILTERING
  # ==========================================================

  def filtered_directory_trusts
    trusts = DirectoryTrust.all

    trusts = apply_search(trusts)

    trusts = apply_directory_filters(trusts)

    trusts = apply_classification_filters(trusts)

    trusts = apply_status_filters(trusts)

    trusts = apply_target_registration_filter(trusts)

    trusts = apply_security_filters(trusts)

    trusts
  end

  # ==========================================================
  # SEARCH
  # ==========================================================

  def apply_search(trusts)
    return trusts if @q.blank?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%"

    trusts.joins(:source_domain).where(
      "directory_trusts.target_dns_name ILIKE :pattern OR " \
      "directory_trusts.target_netbios_name ILIKE :pattern OR " \
      "directory_trusts.ad_object_guid ILIKE :pattern OR " \
      "directory_domains.dns_name ILIKE :pattern",
      pattern: pattern
    )
  end

  # ==========================================================
  # DIRECTORY FILTERS
  # ==========================================================

  def apply_directory_filters(trusts)
    if @forest_id.present?
      trusts = trusts.where(
        source_domain_id: DirectoryDomain.where(
          directory_forest_id: @forest_id
        ).select(:id)
      )
    end

    if @source_domain_id.present?
      trusts = trusts.where(
        source_domain_id: @source_domain_id
      )
    end

    if @target_domain_id.present?
      trusts = trusts.where(
        target_domain_id: @target_domain_id
      )
    end

    trusts
  end

  # ==========================================================
  # CLASSIFICATION FILTERS
  # ==========================================================

  def apply_classification_filters(trusts)
    if @direction.present?
      trusts = trusts.where(direction: @direction)
    end

    if @trust_type.present?
      trusts = trusts.where(trust_type: @trust_type)
    end

    if @trust_scope.present?
      trusts = trusts.where(trust_scope: @trust_scope)
    end

    trusts
  end

  # ==========================================================
  # STATUS FILTERS
  # ==========================================================

  def apply_status_filters(trusts)
    if @status.present?
      trusts = trusts.where(status: @status)
    end

    if @discovery_status.present?
      trusts = trusts.where(
        discovery_status: @discovery_status
      )
    end

    trusts
  end

  # ==========================================================
  # TARGET REGISTRATION FILTER
  # ==========================================================

  def apply_target_registration_filter(trusts)
    case @target_registration
    when "Registered"
      trusts.registered_targets
    when "Unregistered"
      trusts.unregistered_targets
    else
      trusts
    end
  end

  # ==========================================================
  # SECURITY ATTRIBUTE FILTERS
  # ==========================================================

  def apply_security_filters(trusts)
    SECURITY_ATTRIBUTES.each do |attribute|
      selection = @security_filters[attribute]

      next unless SECURITY_ATTRIBUTE_VALUES.key?(selection)

      trusts = trusts.where(
        attribute => SECURITY_ATTRIBUTE_VALUES.fetch(selection)
      )
    end

    trusts
  end

  # ==========================================================
  # CENTRAL DIRECTORY PERMISSIONS
  # ==========================================================


  # ==========================================================
  # TRUST DISCOVERY AUTHORISATION
  # ==========================================================

  def require_trust_discovery_permission
    require_portal_permission(:directory_discover)
  end

  # ==========================================================
  # DISCOVERY IDENTIFIER VALIDATION
  # ==========================================================

  def discovery_identifier(name)
    value = params[name]

    return nil unless value.is_a?(String) ||
                      value.is_a?(Integer)

    text = value.to_s

    return nil unless text.match?(/\A[1-9][0-9]{0,18}\z/)

    identifier = text.to_i

    return nil if identifier > MAX_DISCOVERY_IDENTIFIER

    identifier
  end

  # ==========================================================
  # TRUST DISCOVERY MANAGEMENT CONTEXT
  # ==========================================================

  def load_discovery_management
    @discovery_eligible_domains = []
    @active_trust_discovery_runs = []
    @recent_trust_discovery_runs = []
    @blocked_discovery_forest_ids = []

    return unless @can_discover_directory == true

    @blocked_discovery_forest_ids =
      DirectoryDiscoveryRun.active_runs
                           .distinct
                           .pluck(:directory_forest_id)

    @discovery_eligible_domains =
      DirectoryDomain
        .includes(:directory_forest)
        .order(:dns_name, :id)
        .select do |domain|
          domain.discovery_ready? &&
            !@blocked_discovery_forest_ids.include?(
              domain.directory_forest_id
            )
        end

    trust_runs = DirectoryDiscoveryRun
      .where(discovery_type: TRUST_DISCOVERY_TYPE)
      .where.not(directory_domain_id: nil)
      .includes(:directory_domain, :directory_forest)

    @active_trust_discovery_runs =
      trust_runs.where(status: [ "Pending", "Running" ])
                .order(created_at: :desc, id: :desc)
                .to_a

    @recent_trust_discovery_runs =
      trust_runs.order(created_at: :desc, id: :desc)
                .limit(DISCOVERY_HISTORY_LIMIT)
                .to_a
  end

  def load_directory_permissions
    @can_manage_directory =
      portal_can?(:directory_manage)

    @can_discover_directory =
      portal_can?(:directory_discover)

    @can_view_directory_audit =
      portal_can?(:directory_audit_read)
  end
end
