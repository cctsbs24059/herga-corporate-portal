# frozen_string_literal: true

class DirectoryDomain < ApplicationRecord
  include DirectoryTopologyIntegrity

  DOMAIN_TYPES = [
    "Root",
    "Child",
    "Tree Root"
  ].freeze

  STATUSES = [
    "Active",
    "Inactive",
    "Retired",
    "Unconfirmed"
  ].freeze

  DISCOVERY_STATUSES =
    DirectoryForest::DISCOVERY_STATUSES

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_forest,
             inverse_of: :directory_domains

  has_many :directory_users,
           inverse_of: :directory_domain,
           dependent: :restrict_with_error

  has_many :directory_groups,
           inverse_of: :directory_domain,
           dependent: :restrict_with_error

  belongs_to :parent_domain,
             class_name: "DirectoryDomain",
             optional: true,
             inverse_of: :child_domains

  has_many :child_domains,
           class_name: "DirectoryDomain",
           foreign_key: :parent_domain_id,
           inverse_of: :parent_domain,
           dependent: :restrict_with_error

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :dns_name,
            presence: true,
            length: { maximum: 253 },
            format: {
              with: DirectoryForest::DNS_NAME_FORMAT
            },
            uniqueness: {
              case_sensitive: false
            }

  validates :netbios_name,
            length: { maximum: 15 },
            allow_blank: true

  validates :display_name,
            length: { maximum: 255 },
            allow_blank: true

  validates :ad_object_guid,
            uniqueness: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            },
            allow_nil: true

  validates :domain_sid,
            uniqueness: true,
            allow_nil: true

  validates :domain_type,
            inclusion: { in: DOMAIN_TYPES }

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validate :validate_parent_domain
  validate :validate_forest_root
  validate :validate_child_namespace
  validate :prevent_circular_hierarchy

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:dns_name, :id)
  }

  scope :active_domains, -> {
    where(status: "Active")
  }

  scope :root_domains, -> {
    where(domain_type: "Root")
  }

  scope :child_domain_records, -> {
    where(domain_type: "Child")
  }

  scope :discovery_ready, -> {
    active_domains.where(discovery_enabled: true)
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    display_name.presence ||
      netbios_name.presence ||
      dns_name
  end

  def root_domain?
    domain_type == "Root"
  end

  def child_domain?
    domain_type == "Child"
  end

  def tree_root?
    domain_type == "Tree Root"
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def discovery_ready?
    active? &&
      discovery_enabled? &&
      directory_forest.discovery_ready?
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  def child_domain_count
    child_domains.count
  end

  # ==========================================================
  # DOMAIN HIERARCHY
  # ==========================================================

  def ancestor_domains
    ancestors = []
    visited = [ id ].compact

    current = parent_domain

    while current
      if current.id.present? &&
         visited.include?(current.id)

        raise ArgumentError,
              "Circular directory domain hierarchy detected"
      end

      ancestors << current
      visited << current.id if current.id.present?

      current = current.parent_domain
    end

    ancestors
  end

  def hierarchy_depth
    ancestor_domains.length
  end

  def hierarchy_path
    (ancestor_domains.reverse + [ self ])
      .map(&:dns_name)
      .join(" > ")
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.dns_name = dns_name.to_s.strip.downcase

    self.netbios_name =
      netbios_name.to_s.strip.upcase.presence

    self.display_name =
      display_name.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.domain_sid =
      domain_sid.to_s.strip.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence

    self.pdc_emulator =
      pdc_emulator.to_s.strip.downcase.presence

    self.rid_master =
      rid_master.to_s.strip.downcase.presence

    self.infrastructure_master =
      infrastructure_master.to_s.strip.downcase.presence
  end

  def validate_parent_domain
    if root_domain? || tree_root?
      if parent_domain.present?
        errors.add(
          :parent_domain,
          "must be absent for a root domain"
        )
      end

      return
    end

    return unless child_domain?

    if parent_domain.blank?
      errors.add(
        :parent_domain,
        "is required for a child domain"
      )

      return
    end

    if parent_domain.directory_forest != directory_forest
      errors.add(
        :parent_domain,
        "must belong to the same directory forest"
      )
    end

    if parent_domain == self
      errors.add(
        :parent_domain,
        "cannot reference the domain itself"
      )
    end
  end

  def validate_forest_root
    return unless root_domain?
    return if directory_forest.blank?

    if dns_name != directory_forest.root_domain
      errors.add(
        :dns_name,
        "must match the forest root domain"
      )
    end

    existing_roots =
      directory_forest.directory_domains
                      .where(domain_type: "Root")

    if persisted?
      existing_roots = existing_roots.where.not(id: id)
    end

    if existing_roots.exists?
      errors.add(
        :domain_type,
        "only one forest root domain is permitted"
      )
    end
  end

  def validate_child_namespace
    return unless child_domain?
    return if parent_domain.blank?
    return if dns_name.blank?

    parent_dns = parent_domain.dns_name.to_s
    suffix = ".#{parent_dns}"

    unless dns_name.end_with?(suffix)
      errors.add(
        :dns_name,
        "must belong to the parent domain namespace"
      )

      return
    end

    child_label = dns_name.delete_suffix(suffix)

    if child_label.blank? || child_label.include?(".")
      errors.add(
        :dns_name,
        "must be an immediate child of the parent domain"
      )
    end
  end

  def prevent_circular_hierarchy
    visited = {}
    current = parent_domain

    while current
      identity = current.id || current.object_id

      if current == self || visited[identity]
        errors.add(
          :parent_domain,
          "would create a circular domain hierarchy"
        )

        return
      end

      visited[identity] = true
      current = current.parent_domain
    end
  end
end
