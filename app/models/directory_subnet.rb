# frozen_string_literal: true

require "ipaddr"

class DirectorySubnet < ApplicationRecord
  include DirectoryTopologyIntegrity

  STATUSES = [
    "Active",
    "Inactive",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES =
    DirectoryForest::DISCOVERY_STATUSES

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_forest

  belongs_to :directory_site,
             optional: true

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :network,
            presence: true,
            uniqueness: {
              scope: :directory_forest_id
            }

  validates :display_name,
            length: { maximum: 255 },
            allow_blank: true

  validates :ad_object_guid,
            uniqueness: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            },
            allow_nil: true

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validate :validate_network
  validate :validate_site_forest

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:network, :id)
  }

  scope :active_subnets, -> {
    where(status: "Active")
  }

  scope :assigned_subnets, -> {
    where.not(directory_site_id: nil)
  }

  scope :unassigned_subnets, -> {
    where(directory_site_id: nil)
  }

  scope :ipv4_subnets, -> {
    where("family(network) = 4")
  }

  scope :ipv6_subnets, -> {
    where("family(network) = 6")
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    display_name.presence || cidr_notation
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def site_assigned?
    directory_site_id.present?
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  # ==========================================================
  # NETWORK INFORMATION
  # ==========================================================

  def network_address
    parsed_network&.to_s
  end

  def prefix_length
    parsed_network&.prefix
  end

  def cidr_notation
    address = parsed_network

    return unless address

    "#{address}/#{address.prefix}"
  end

  def ipv4?
    parsed_network&.ipv4? == true
  end

  def ipv6?
    parsed_network&.ipv6? == true
  end

  def address_family
    return "IPv4" if ipv4?
    return "IPv6" if ipv6?

    "Unknown"
  end

  def total_addresses
    address = parsed_network

    return unless address

    address_bits = address.ipv4? ? 32 : 128

    2**(address_bits - address.prefix)
  end

  def first_address
    parsed_network&.to_range&.first&.to_s
  end

  def last_address
    parsed_network&.to_range&.last&.to_s
  end

  # ==========================================================
  # NETWORK MEMBERSHIP
  # ==========================================================

  def contains_address?(value)
    subnet = parsed_network

    return false unless subnet

    candidate = value.to_s.strip

    return false if candidate.blank?
    return false if candidate.include?("/")

    address = IPAddr.new(candidate)

    return false unless subnet.family == address.family

    subnet.include?(address)

  rescue IPAddr::InvalidAddressError,
         IPAddr::AddressFamilyError,
         IPAddr::InvalidPrefixError

    false
  end

  def overlaps_with?(other_subnet)
    first = parsed_network

    second =
      if other_subnet.is_a?(DirectorySubnet)
        other_subnet.send(:parsed_network)
      else
        IPAddr.new(other_subnet.to_s)
      end

    return false unless first && second
    return false unless first.family == second.family

    first.include?(second) || second.include?(first)

  rescue IPAddr::InvalidAddressError,
         IPAddr::AddressFamilyError,
         IPAddr::InvalidPrefixError

    false
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.display_name =
      display_name.to_s.strip.presence

    self.location =
      location.to_s.strip.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence
  end

  def parsed_network
    return if network.blank?

    return network if network.is_a?(IPAddr)

    IPAddr.new(network.to_s)

  rescue IPAddr::InvalidAddressError,
         IPAddr::AddressFamilyError,
         IPAddr::InvalidPrefixError

    nil
  end

  def validate_network
    raw_value = network_before_type_cast

    if raw_value.is_a?(String) &&
       !raw_value.include?("/")

      errors.add(
        :network,
        "must include a CIDR prefix length"
      )

      return
    end

    if parsed_network.nil?
      errors.add(
        :network,
        "must be a valid IPv4 or IPv6 CIDR network"
      )
    end
  end

  def validate_site_forest
    return if directory_site.blank?
    return if directory_forest.blank?

    if directory_site.directory_forest != directory_forest
      errors.add(
        :directory_site,
        "must belong to the same directory forest"
      )
    end
  end
end
