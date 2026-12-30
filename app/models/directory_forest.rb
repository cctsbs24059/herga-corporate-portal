# frozen_string_literal: true

class DirectoryForest < ApplicationRecord
  STATUSES = [
    "Active",
    "Inactive",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES = [
    "Pending",
    "Running",
    "Successful",
    "Partial",
    "Failed"
  ].freeze

  DNS_NAME_FORMAT = /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

  GUID_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  # ==========================================================
  # PRIMARY ASSOCIATIONS
  # ==========================================================

  has_many :directory_domains,
           inverse_of: :directory_forest,
           dependent: :restrict_with_error

  has_many :directory_users,
           through: :directory_domains

  has_many :directory_groups,
           through: :directory_domains

  # ==========================================================
  # ENTERPRISE DIRECTORY TOPOLOGY
  # ==========================================================
  # The concern must be included after directory_domains
  # because it declares associations through directory_domains.

  include DirectoryTopologyIntegrity

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :name,
            presence: true,
            length: { maximum: 253 },
            format: { with: DNS_NAME_FORMAT },
            uniqueness: { case_sensitive: false }

  validates :root_domain,
            presence: true,
            length: { maximum: 253 },
            format: { with: DNS_NAME_FORMAT },
            uniqueness: { case_sensitive: false }

  validates :display_name,
            length: { maximum: 255 },
            allow_blank: true

  validates :ad_object_guid,
            uniqueness: true,
            format: { with: GUID_FORMAT },
            allow_nil: true

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validate :root_domain_consistency

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:name, :id)
  }

  scope :active_forests, -> {
    where(status: "Active")
  }

  scope :discovery_ready, -> {
    active_forests.where(discovery_enabled: true)
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    display_name.presence || name.upcase
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def discovery_ready?
    active? && discovery_enabled?
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  def root_domain_record
    directory_domains.find_by(domain_type: "Root")
  end

  def domain_count
    directory_domains.count
  end

  def active_domain_count
    directory_domains.active_domains.count
  end

  def child_domain_count
    directory_domains.where(domain_type: "Child").count
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.name = name.to_s.strip.downcase
    self.root_domain = root_domain.to_s.strip.downcase
    self.display_name = display_name.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence
  end

  def root_domain_consistency
    return if root_domain.blank?

    existing_root = root_domain_record
    return unless existing_root

    return if existing_root.dns_name == root_domain

    errors.add(
      :root_domain,
      "must match the registered forest root domain"
    )
  end
end
