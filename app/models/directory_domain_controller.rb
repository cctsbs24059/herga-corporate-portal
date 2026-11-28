# frozen_string_literal: true

require "ipaddr"

class DirectoryDomainController < ApplicationRecord
  include DirectoryTopologyIntegrity

  STATUSES = [
    "Active",
    "Maintenance",
    "Inactive",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES =
    DirectoryForest::DISCOVERY_STATUSES

  FSMO_ROLES = {
    pdc_emulator: "PDC Emulator",
    rid_master: "RID Master",
    infrastructure_master: "Infrastructure Master",
    schema_master: "Schema Master",
    domain_naming_master: "Domain Naming Master"
  }.freeze

  HOSTNAME_FORMAT =
    /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_domain

  belongs_to :directory_site,
             optional: true,
             inverse_of: :directory_domain_controllers

  belongs_to :infrastructure_asset,
             optional: true

  delegate :directory_forest,
           to: :directory_domain,
           allow_nil: true

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :hostname,
            presence: true,
            format: { with: HOSTNAME_FORMAT }

  validates :fqdn,
            presence: true,
            length: { maximum: 253 },
            format: {
              with: DirectoryForest::DNS_NAME_FORMAT
            },
            uniqueness: {
              case_sensitive: false
            }

  validates :ad_object_guid,
            uniqueness: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            },
            allow_nil: true

  validates :infrastructure_asset_id,
            uniqueness: true,
            allow_nil: true

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validates :ldap_port,
            :ldaps_port,
            :global_catalog_port,
            :global_catalog_ssl_port,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 1,
              less_than_or_equal_to: 65_535
            }

  validate :validate_site_forest
  validate :validate_ip_addresses
  validate :validate_hostname_consistency
  validate :validate_infrastructure_identity
  validate :validate_fsmo_eligibility

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:hostname, :id)
  }

  scope :active_controllers, -> {
    where(status: "Active")
  }

  scope :global_catalogs, -> {
    where(global_catalog: true)
  }

  scope :writable_controllers, -> {
    where(read_only: false)
  }

  scope :read_only_controllers, -> {
    where(read_only: true)
  }

  scope :pdc_emulators, -> {
    where(pdc_emulator: true)
  }

  scope :linked_assets, -> {
    where.not(infrastructure_asset_id: nil)
  }

  scope :unlinked_assets, -> {
    where(infrastructure_asset_id: nil)
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    hostname
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def writable?
    read_only == false
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  def infrastructure_linked?
    infrastructure_asset_id.present?
  end

  def controller_type
    case read_only
    when true
      "Read-only Domain Controller"
    when false
      "Writable Domain Controller"
    else
      "Unknown"
    end
  end

  # ==========================================================
  # FSMO ROLE METHODS
  # ==========================================================

  def fsmo_roles
    FSMO_ROLES.filter_map do |attribute, label|
      label if public_send(attribute) == true
    end
  end

  def fsmo_role_holder?
    fsmo_roles.any?
  end

  def fsmo_role_count
    fsmo_roles.length
  end

  # ==========================================================
  # DIRECTORY ENDPOINT METHODS
  # ==========================================================

  def ldap_endpoint
    "ldap://#{fqdn}:#{ldap_port}"
  end

  def ldaps_endpoint
    "ldaps://#{fqdn}:#{ldaps_port}"
  end

  def global_catalog_endpoint
    return unless global_catalog == true

    "ldap://#{fqdn}:#{global_catalog_port}"
  end

  def secure_global_catalog_endpoint
    return unless global_catalog == true

    "ldaps://#{fqdn}:#{global_catalog_ssl_port}"
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.hostname =
      hostname.to_s.strip.upcase

    self.fqdn =
      fqdn.to_s.strip.downcase

    self.ipv4_address =
      ipv4_address.to_s.strip.presence

    self.ipv6_address =
      ipv6_address.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence

    self.operating_system =
      operating_system.to_s.strip.presence

    self.operating_system_version =
      operating_system_version.to_s.strip.presence
  end

  def validate_site_forest
    return if directory_site.blank?
    return if directory_domain.blank?

    if directory_site.directory_forest_id !=
       directory_domain.directory_forest_id

      errors.add(
        :directory_site,
        "must belong to the same forest as the domain"
      )
    end
  end

  def validate_hostname_consistency
    return if hostname.blank? || fqdn.blank?

    unless fqdn.split(".").first.casecmp?(hostname)
      errors.add(
        :fqdn,
        "must match the domain controller hostname"
      )
    end
  end

  def validate_ip_addresses
    validate_ip_address(:ipv4_address, :ipv4?)
    validate_ip_address(:ipv6_address, :ipv6?)
  end

  def validate_ip_address(attribute, version_method)
    value = public_send(attribute)

    return if value.blank?

    if value.include?("/")
      errors.add(attribute, "must be a host address")
      return
    end

    address = IPAddr.new(value)

    unless address.public_send(version_method)
      errors.add(attribute, "has an incorrect IP version")
    end

  rescue IPAddr::InvalidAddressError,
         IPAddr::AddressFamilyError

    errors.add(attribute, "must be a valid IP address")
  end

  def validate_infrastructure_identity
    return if infrastructure_asset.blank?

    asset_fqdn =
      infrastructure_asset.fqdn.to_s.strip.downcase

    if asset_fqdn.blank? || asset_fqdn != fqdn
      errors.add(
        :infrastructure_asset,
        "must have the same fully qualified hostname"
      )
    end
  end

  def validate_fsmo_eligibility
    return unless read_only == true
    return unless fsmo_role_holder?

    errors.add(
      :base,
      "A read-only domain controller cannot hold FSMO roles"
    )
  end
end
