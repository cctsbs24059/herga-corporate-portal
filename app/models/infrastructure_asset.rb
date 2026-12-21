# frozen_string_literal: true

require "ipaddr"

class InfrastructureAsset < ApplicationRecord
  # ==========================================================
  # CONSTANTS
  # ==========================================================

  ASSET_TYPES = [
    "Windows Server",
    "Windows Workstation",
    "Linux Workstation",
    "macOS Workstation",
    "Unclassified Computer",
    "Linux Server",
    "Hyper-V Host",
    "Virtual Machine",
    "Network Switch",
    "Router",
    "Firewall",
    "NAS",
    "Storage System",
    "Other"
  ].freeze

  DIRECTORY_DISCOVERY_STATUSES = [
    "Pending",
    "Successful",
    "Failed"
  ].freeze

  ENVIRONMENTS = [
    "Production",
    "Development",
    "Test",
    "Disaster Recovery",
    "Other"
  ].freeze

  STATUSES = [
    "Active",
    "Maintenance",
    "Retired"
  ].freeze

  SOURCES = [
    "Manual",
    "Active Directory"
  ].freeze

  # ==========================================================
  # ENTERPRISE DIRECTORY ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_discovery_run,
             optional: true

  belongs_to :directory_domain,
             optional: true

  belongs_to :directory_site,
             optional: true

  belongs_to :directory_subnet,
             optional: true

  has_one :directory_domain_controller,
          inverse_of: :infrastructure_asset,
          dependent: :restrict_with_error

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers
  before_update :record_availability_policy_transition

  validates :availability_monitoring_override,
            inclusion: { in: Infrastructure::AvailabilityPolicy::OVERRIDES }

  scope :availability_eligible, -> { Infrastructure::AvailabilityPolicy.scope(self) }

  def availability_monitoring_eligible?
    Infrastructure::AvailabilityPolicy.eligible?(self)
  end

  def availability_monitoring_reason
    Infrastructure::AvailabilityPolicy.reason(self)
  end


  # ==========================================================
  # EXISTING INFRASTRUCTURE VALIDATIONS
  # ==========================================================

  validates :hostname,
            presence: true,
            length: { maximum: 255 }

  validates :fqdn,
            length: { maximum: 255 }

  validates :ip_address,
            length: { maximum: 45 }

  validates :asset_type,
            inclusion: { in: ASSET_TYPES }

  validates :environment,
            inclusion: { in: ENVIRONMENTS }

  validates :status,
            inclusion: { in: STATUSES }

  validates :source,
            inclusion: { in: SOURCES }

  validates :ad_object_guid,
            uniqueness: true,
            allow_blank: true

  validates :fqdn,
            uniqueness: {
              case_sensitive: false
            },
            allow_blank: true

  validate :valid_ip_address

  # ==========================================================
  # ENTERPRISE DIRECTORY VALIDATIONS
  # ==========================================================

  validates :ad_computer_account_name,
            length: { maximum: 256 },
            allow_blank: true

  validates :directory_discovery_status,
            inclusion: { in: DIRECTORY_DISCOVERY_STATUSES }

  validates :ad_object_sid,
            length: { maximum: 255 },
            format: { with: /\AS-1-(?:\d+-)*\d+\z/ },
            allow_nil: true

  validates :ad_object_sid,
            uniqueness: { scope: :directory_domain_id },
            if: -> {
              directory_domain_id.present? &&
                ad_object_sid.present?
            }

  validates :ad_user_account_control,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: 4_294_967_295
            },
            allow_nil: true

  validates :ad_operating_system_service_pack,
            length: { maximum: 255 },
            allow_nil: true

  validate :validate_directory_observation
  validate :validate_discovery_provenance
  validate :validate_persistent_directory_identity

  validate :validate_directory_references
  validate :validate_directory_forest_consistency
  validate :validate_site_subnet_consistency
  validate :validate_subnet_membership
  validate :validate_domain_controller_consistency

  # ==========================================================
  # EXISTING INFRASTRUCTURE SCOPES
  # ==========================================================

  scope :active_assets, -> {
    where(status: "Active")
  }

  scope :ordered, -> {
    order(:hostname, :id)
  }

  scope :manual_assets, -> {
    where(source: "Manual")
  }

  scope :directory_assets, -> {
    where(source: "Active Directory")
  }

  # ==========================================================
  # ENTERPRISE DIRECTORY SCOPES
  # ==========================================================

  scope :successfully_directory_discovered, -> {
    where(directory_discovery_status: "Successful")
  }

  scope :directory_discovery_pending, -> {
    where(directory_discovery_status: "Pending")
  }

  scope :directory_discovery_failed, -> {
    where(directory_discovery_status: "Failed")
  }

  scope :workstation_assets, -> {
    where(asset_type: [
      "Windows Workstation",
      "Linux Workstation",
      "macOS Workstation"
    ])
  }

  scope :domain_assigned, -> {
    where.not(directory_domain_id: nil)
  }

  scope :domain_unassigned, -> {
    where(directory_domain_id: nil)
  }

  scope :site_assigned, -> {
    where.not(directory_site_id: nil)
  }

  scope :site_unassigned, -> {
    where(directory_site_id: nil)
  }

  scope :subnet_assigned, -> {
    where.not(directory_subnet_id: nil)
  }

  scope :subnet_unassigned, -> {
    where(directory_subnet_id: nil)
  }

  scope :for_domain, ->(domain) {
    where(directory_domain: domain)
  }

  scope :for_site, ->(site) {
    where(directory_site: site)
  }

  scope :for_subnet, ->(subnet) {
    where(directory_subnet: subnet)
  }

  scope :for_forest, ->(forest) {
    left_outer_joins(
      :directory_domain,
      :directory_site,
      :directory_subnet
    ).where(
      "directory_domains.directory_forest_id = :id OR " \
      "directory_sites.directory_forest_id = :id OR " \
      "directory_subnets.directory_forest_id = :id",
      id: forest.id
    ).distinct
  }

  scope :ad_enabled_assets, -> {
    where(ad_enabled: true)
  }

  scope :ad_disabled_assets, -> {
    where(ad_enabled: false)
  }

  scope :ad_unknown_assets, -> {
    where(ad_enabled: nil)
  }

  scope :domain_controller_assets, -> {
    joins(:directory_domain_controller).distinct
  }

  # ==========================================================
  # EXISTING CLASSIFICATION METHODS
  # ==========================================================

  def directory_discovered?
    directory_discovery_status == "Successful"
  end

  def directory_identity_verified?
    directory_discovered? &&
      directory_domain_id.present? &&
      ad_object_guid.present? &&
      ad_object_sid.present?
  end

  def workstation?
    [
      "Windows Workstation",
      "Linux Workstation",
      "macOS Workstation"
    ].include?(asset_type)
  end

  def directory_managed?
    source == "Active Directory"
  end

  def manually_registered?
    source == "Manual"
  end

  # ==========================================================
  # DIRECTORY MEMBERSHIP METHODS
  # ==========================================================

  def directory_forest
    directory_domain&.directory_forest ||
      directory_site&.directory_forest ||
      directory_subnet&.directory_forest
  end

  def directory_forest_name
    directory_forest&.name
  end

  def directory_domain_name
    directory_domain&.dns_name
  end

  def directory_site_name
    directory_site&.name
  end

  def directory_subnet_name
    directory_subnet&.cidr_notation
  end

  def domain_assigned?
    directory_domain.present?
  end

  def site_assigned?
    directory_site.present?
  end

  def subnet_assigned?
    directory_subnet.present?
  end

  def directory_classified?
    domain_assigned? ||
      site_assigned? ||
      subnet_assigned?
  end

  def domain_controller?
    directory_domain_controller.present?
  end

  # ==========================================================
  # ACTIVE DIRECTORY ACCOUNT STATUS
  # ==========================================================

  def ad_account_status
    case ad_enabled
    when true
      "Enabled"
    when false
      "Disabled"
    else
      "Unknown"
    end
  end

  def ad_account_enabled?
    ad_enabled == true
  end

  def ad_account_disabled?
    ad_enabled == false
  end

  def ad_account_status_known?
    !ad_enabled.nil?
  end

  # ==========================================================
  # INFRASTRUCTURE IDENTITY METHODS
  # ==========================================================

  def display_label
    fqdn.presence || hostname
  end

  def directory_identity
    return ad_object_guid if ad_object_guid.present?
    return fqdn if fqdn.present?

    nil
  end

  def domain_qualified_hostname
    return fqdn if fqdn.present?
    return hostname unless domain_assigned?

    "#{hostname.downcase}.#{directory_domain.dns_name}"
  end

  def domain_qualified_account_name
    return unless domain_assigned?
    return if ad_computer_account_name.blank?
    return if directory_domain.netbios_name.blank?

    "#{directory_domain.netbios_name}\\#{ad_computer_account_name}"
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def record_availability_policy_transition
    before = Struct.new(:status, :asset_type, :availability_monitoring_override).new(
      status_in_database, asset_type_in_database, availability_monitoring_override_in_database
    )
    if Infrastructure::AvailabilityPolicy.eligible?(before) != availability_monitoring_eligible?
      self.availability_policy_changed_at = Time.current
    end
  end

  def normalise_identifiers
    self.hostname =
      hostname.to_s.strip.upcase

    self.fqdn =
      fqdn.to_s.strip.downcase.presence

    self.ip_address =
      ip_address.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.ad_object_sid =
      ad_object_sid.to_s.strip.upcase.presence

    self.ad_computer_account_name =
      ad_computer_account_name.to_s.strip.upcase.presence
  end

  # ==========================================================
  # IP ADDRESS VALIDATION
  # ==========================================================

  def validate_directory_observation
    if first_directory_discovered_at.present? &&
       last_directory_discovered_at.present? &&
       last_directory_discovered_at < first_directory_discovered_at

      errors.add(
        :last_directory_discovered_at,
        "must not precede the first directory observation"
      )
    end

    return unless directory_discovered?

    %i[
      directory_domain
      ad_object_guid
      ad_object_sid
      first_directory_discovered_at
      last_directory_discovered_at
    ].each do |attribute|
      if public_send(attribute).blank?
        errors.add(attribute, "is required for successful discovery")
      end
    end

    if ad_object_guid.present? &&
       !ad_object_guid.match?(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i)

      errors.add(:ad_object_guid, "must be a valid GUID")
    end
  end

  def validate_discovery_provenance
    return if directory_discovery_run_id.blank?

    run = directory_discovery_run

    if run.blank?
      errors.add(
        :directory_discovery_run,
        "must reference an existing discovery run"
      )
      return
    end

    unless run.discovery_type == "Infrastructure"
      errors.add(
        :directory_discovery_run,
        "must be an infrastructure discovery run"
      )
    end

    unless directory_domain_id.present? &&
           run.directory_domain_id == directory_domain_id

      errors.add(
        :directory_discovery_run,
        "must belong to the asset directory domain"
      )
    end
  end

  def validate_persistent_directory_identity
    return unless persisted?
    return unless directory_discovery_status_in_database == "Successful"

    %i[
      directory_domain_id
      ad_object_guid
      ad_object_sid
      first_directory_discovered_at
    ].each do |attribute|
      if will_save_change_to_attribute?(attribute)
        errors.add(attribute, "cannot change after verified discovery")
      end
    end
  end

  def valid_ip_address
    return if ip_address.blank?

    IPAddr.new(ip_address)

  rescue IPAddr::InvalidAddressError,
         IPAddr::AddressFamilyError,
         IPAddr::InvalidPrefixError

    errors.add(
      :ip_address,
      "must be a valid IPv4 or IPv6 address"
    )
  end

  # ==========================================================
  # DIRECTORY REFERENCE VALIDATION
  # ==========================================================

  def validate_directory_references
    %i[
      directory_domain
      directory_site
      directory_subnet
    ].each do |attribute|
      reference_id = public_send("#{attribute}_id")

      if reference_id.present? &&
         public_send(attribute).blank?

        errors.add(
          attribute,
          "must reference an existing directory record"
        )
      end
    end
  end

  # ==========================================================
  # FOREST CONSISTENCY VALIDATION
  # ==========================================================

  def validate_directory_forest_consistency
    forests = [
      directory_domain&.directory_forest,
      directory_site&.directory_forest,
      directory_subnet&.directory_forest
    ].compact.uniq

    return if forests.length <= 1

    errors.add(
      :base,
      "Directory domain, site and subnet must belong " \
      "to the same directory forest"
    )
  end

  # ==========================================================
  # SITE AND SUBNET CONSISTENCY
  # ==========================================================

  def validate_site_subnet_consistency
    return if directory_site.blank?
    return if directory_subnet.blank?
    return if directory_subnet.directory_site.blank?

    return if directory_subnet.directory_site ==
              directory_site

    errors.add(
      :directory_subnet,
      "must belong to the selected directory site"
    )
  end

  # ==========================================================
  # NETWORK MEMBERSHIP VALIDATION
  # ==========================================================

  def validate_subnet_membership
    return if directory_subnet.blank?
    return if ip_address.blank?

    return if directory_subnet.contains_address?(
      ip_address
    )

    errors.add(
      :ip_address,
      "must belong to the selected directory subnet"
    )
  end

  # ==========================================================
  # DOMAIN CONTROLLER CONSISTENCY
  # ==========================================================

  def validate_domain_controller_consistency
    controller = directory_domain_controller

    return if controller.blank?

    if fqdn.blank? ||
       !fqdn.casecmp?(controller.fqdn.to_s)

      errors.add(
        :fqdn,
        "must match the linked domain controller"
      )
    end

    if directory_domain.present? &&
       directory_domain != controller.directory_domain

      errors.add(
        :directory_domain,
        "must match the linked domain controller domain"
      )
    end

    if directory_site.present? &&
       controller.directory_site.present? &&
       directory_site != controller.directory_site

      errors.add(
        :directory_site,
        "must match the linked domain controller site"
      )
    end

    if directory_forest.present? &&
       directory_forest != controller.directory_forest

      errors.add(
        :base,
        "Infrastructure asset and domain controller " \
        "must belong to the same directory forest"
      )
    end
  end
end
