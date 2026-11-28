# frozen_string_literal: true

require "ipaddr"

class InfrastructureAsset < ApplicationRecord
  # ==========================================================
  # CONSTANTS
  # ==========================================================

  ASSET_TYPES = [
    "Windows Server",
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

  def normalise_identifiers
    self.hostname =
      hostname.to_s.strip.upcase

    self.fqdn =
      fqdn.to_s.strip.downcase.presence

    self.ip_address =
      ip_address.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.ad_computer_account_name =
      ad_computer_account_name.to_s.strip.upcase.presence
  end

  # ==========================================================
  # IP ADDRESS VALIDATION
  # ==========================================================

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