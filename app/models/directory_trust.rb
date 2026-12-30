# frozen_string_literal: true

class DirectoryTrust < ApplicationRecord
  DIRECTIONS = [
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

  STATUSES = [
    "Active",
    "Inactive",
    "Unconfirmed",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES =
    DirectoryForest::DISCOVERY_STATUSES

  # Allows observed legacy trust names to be inventoried,
  # including names containing underscores.
  #
  # This does not establish that a target is a valid
  # DNS hostname or an approved LDAP endpoint.

  TRUST_TARGET_FORMAT =
    /\A[a-z0-9_](?:[a-z0-9_.-]*[a-z0-9_])?\z/i

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :source_domain,
             class_name: "DirectoryDomain"

  belongs_to :target_domain,
             class_name: "DirectoryDomain",
             optional: true

  delegate :directory_forest,
           to: :source_domain,
           allow_nil: true

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :target_dns_name,
            presence: true,
            length: { maximum: 253 },
            format: {
              with: TRUST_TARGET_FORMAT
            },
            uniqueness: {
              scope: :source_domain_id,
              case_sensitive: false
            }

  validates :target_netbios_name,
            length: { maximum: 15 },
            allow_blank: true

  validates :direction,
            inclusion: { in: DIRECTIONS }

  validates :trust_type,
            inclusion: { in: TRUST_TYPES }

  validates :trust_scope,
            inclusion: { in: TRUST_SCOPES }

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validates :ad_object_guid,
            uniqueness: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            },
            allow_nil: true

  validates :trust_attributes,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: 4_294_967_295
            },
            allow_nil: true

  validate :prevent_self_trust
  validate :validate_target_identity
  validate :validate_forest_consistency
  validate :validate_scope_consistency

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:target_dns_name, :id)
  }

  scope :active_trusts, -> {
    where(status: "Active")
  }

  scope :intra_forest_trusts, -> {
    where(intra_forest: true)
  }

  scope :outside_forest_trusts, -> {
    where(intra_forest: false)
  }

  scope :bidirectional_trusts, -> {
    where(direction: "Bidirectional")
  }

  scope :unconfirmed_trusts, -> {
    where(status: "Unconfirmed")
  }

  scope :registered_targets, -> {
    where.not(target_domain_id: nil)
  }

  scope :unregistered_targets, -> {
    where(target_domain_id: nil)
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    "#{source_domain.dns_name} - #{target_dns_name}"
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def unconfirmed?
    status == "Unconfirmed"
  end

  def bidirectional?
    direction == "Bidirectional"
  end

  def inbound?
    [ "Inbound", "Bidirectional" ].include?(direction)
  end

  def outbound?
    [ "Outbound", "Bidirectional" ].include?(direction)
  end

  def target_registered?
    target_domain_id.present?
  end

  def outside_forest?
    intra_forest == false
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  def trust_classification
    return "Intra-Forest" if intra_forest == true

    return trust_scope if trust_scope != "Unknown"

    return "Outside Forest" if intra_forest == false

    "Unknown"
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.target_dns_name =
      target_dns_name.to_s.strip.downcase

    self.target_netbios_name =
      target_netbios_name.to_s.strip.upcase.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence
  end

  def prevent_self_trust
    return if source_domain.blank?

    if source_domain.dns_name == target_dns_name ||
       source_domain == target_domain

      errors.add(
        :target_dns_name,
        "cannot reference the source domain"
      )
    end
  end

  def validate_target_identity
    return if target_domain.blank?

    unless target_domain.dns_name == target_dns_name
      errors.add(
        :target_domain,
        "must match the registered trust target name"
      )
    end
  end

  def validate_forest_consistency
    return if source_domain.blank?
    return if target_domain.blank?
    return if intra_forest.nil?

    same_forest =
      source_domain.directory_forest_id ==
      target_domain.directory_forest_id

    if intra_forest != same_forest
      errors.add(
        :intra_forest,
        "does not match the registered forest relationship"
      )
    end
  end

  def validate_scope_consistency
    if trust_scope == "Intra-Forest" &&
       intra_forest == false

      errors.add(
        :trust_scope,
        "conflicts with the outside-forest classification"
      )
    end

    if [ "Forest", "External", "Realm" ].include?(trust_scope) &&
       intra_forest == true

      errors.add(
        :trust_scope,
        "conflicts with the intra-forest classification"
      )
    end
  end
end
