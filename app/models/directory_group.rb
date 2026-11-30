# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5g.2b - Persistent Enterprise Directory Group Model
# ============================================================

class DirectoryGroup < ApplicationRecord

  # Enterprise group membership relationships.
  has_many :directory_group_memberships,
           inverse_of: :directory_group,
           dependent: :restrict_with_error

  has_many :parent_group_memberships,
           class_name: "DirectoryGroupMembership",
           foreign_key: :member_directory_group_id,
           dependent: :restrict_with_error

  has_many :member_directory_users,
           through: :directory_group_memberships,
           source: :member_directory_user

  has_many :member_directory_groups,
           through: :directory_group_memberships,
           source: :member_directory_group

  has_many :parent_directory_groups,
           through: :parent_group_memberships,
           source: :directory_group

  # ==========================================================
  # CONSTANTS
  # ==========================================================

  STATUSES = [
    "Active",
    "Missing",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES = [
    "Pending",
    "Successful",
    "Failed"
  ].freeze

  GROUP_SCOPES = [
    "Global",
    "Universal",
    "Domain Local",
    "Builtin Local",
    "Unknown"
  ].freeze

  GROUP_CATEGORIES = [
    "Security",
    "Distribution",
    "Unknown"
  ].freeze

  MEMBERSHIP_DISCOVERY_STATUSES = [
    "Pending",
    "Successful",
    "Partial",
    "Failed"
  ].freeze

  GUID_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  SID_FORMAT = /\AS-1-[0-9]+(?:-[0-9]+)+\z/

  SECURITY_OBSERVATION_ATTRIBUTES = %i[
    security_enabled
    built_in
    is_critical_system_object
  ].freeze

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_domain

  belongs_to :directory_discovery_run,
             optional: true

  has_one :directory_forest,
          through: :directory_domain

  # ==========================================================
  # IDENTITY VALIDATIONS
  # ==========================================================

  validates :ad_object_guid,
            presence: true,
            format: { with: GUID_FORMAT },
            uniqueness: { scope: :directory_domain_id }

  validates :object_sid,
            length: { maximum: 255 },
            format: { with: SID_FORMAT },
            allow_nil: true

  validates :sam_account_name,
            presence: true,
            length: { maximum: 256 }

  validates :distinguished_name,
            presence: true

  validates :common_name,
            :display_name,
            length: { maximum: 255 },
            allow_nil: true

  validates :email,
            length: { maximum: 1024 },
            allow_nil: true

  # ==========================================================
  # CLASSIFICATION VALIDATIONS
  # ==========================================================

  validates :group_scope,
            inclusion: { in: GROUP_SCOPES }

  validates :group_category,
            inclusion: { in: GROUP_CATEGORIES }

  validates :group_type,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: -2_147_483_648,
              less_than_or_equal_to: 4_294_967_295
            },
            allow_nil: true

  # ==========================================================
  # SECURITY OBSERVATION VALIDATIONS
  # ==========================================================

  validates :admin_count,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: 2_147_483_647
            },
            allow_nil: true

  validate :validate_security_observations

  validate :validate_category_consistency

  # ==========================================================
  # LIFECYCLE AND DISCOVERY VALIDATIONS
  # ==========================================================

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validates :membership_discovery_status,
            inclusion: { in: MEMBERSHIP_DISCOVERY_STATUSES }

  validates :direct_member_count,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: 9_223_372_036_854_775_807
            },
            allow_nil: true

  validate :validate_observation_timestamps

  validate :validate_successful_discovery

  validate :validate_membership_observations

  validate :validate_discovery_run_provenance

  validate :validate_persistent_identity,
           on: :update

  # ==========================================================
  # INVENTORY SCOPES
  # ==========================================================

  scope :active, -> { where(status: "Active") }

  scope :missing, -> { where(status: "Missing") }

  scope :retired, -> { where(status: "Retired") }

  scope :security_groups, -> {
    where(group_category: "Security")
  }

  scope :distribution_groups, -> {
    where(group_category: "Distribution")
  }

  scope :unknown_category, -> {
    where(group_category: "Unknown")
  }

  scope :global_groups, -> {
    where(group_scope: "Global")
  }

  scope :universal_groups, -> {
    where(group_scope: "Universal")
  }

  scope :domain_local_groups, -> {
    where(group_scope: "Domain Local")
  }

  scope :builtin_local_groups, -> {
    where(group_scope: "Builtin Local")
  }

  scope :unknown_scope, -> {
    where(group_scope: "Unknown")
  }

  scope :security_enabled_groups, -> {
    where(security_enabled: true)
  }

  scope :builtin_groups, -> {
    where(built_in: true)
  }

  scope :admin_count_flagged, -> {
    where("directory_groups.admin_count > 0")
  }

  scope :critical_system_groups, -> {
    where(is_critical_system_object: true)
  }

  scope :membership_pending, -> {
    where(membership_discovery_status: "Pending")
  }

  scope :membership_successful, -> {
    where(membership_discovery_status: "Successful")
  }

  scope :membership_partial, -> {
    where(membership_discovery_status: "Partial")
  }

  scope :membership_failed, -> {
    where(membership_discovery_status: "Failed")
  }

  scope :successfully_discovered, -> {
    where(discovery_status: "Successful")
  }

  scope :ordered, -> {
    order(:sam_account_name, :directory_domain_id, :id)
  }

  # ==========================================================
  # DISPLAY AND CLASSIFICATION HELPERS
  # ==========================================================

  def display_label
    display_name.presence ||
      common_name.presence ||
      sam_account_name.presence ||
      ad_object_guid
  end

  def security_group?
    group_category == "Security"
  end

  def distribution_group?
    group_category == "Distribution"
  end

  def builtin_group?
    built_in == true
  end

  def admin_count_flagged?
    admin_count.present? && admin_count.positive?
  end

  def critical_system_group?
    is_critical_system_object == true
  end

  def active?
    status == "Active"
  end

  def missing?
    status == "Missing"
  end

  def retired?
    status == "Retired"
  end

  def membership_discovered?
    membership_discovery_status == "Successful"
  end

  def membership_count_known?
    !direct_member_count.nil?
  end

  # ==========================================================
  # PRIVATE VALIDATION METHODS
  # ==========================================================

  private

  def validate_security_observations
    SECURITY_OBSERVATION_ATTRIBUTES.each do |attribute|
      raw_value = read_attribute_before_type_cast(attribute)

      next if raw_value.nil?
      next if raw_value.equal?(true)
      next if raw_value.equal?(false)

      errors.add(attribute, "must be true, false or nil")
    end
  end

  def validate_category_consistency
    if group_category == "Security" && security_enabled == false
      errors.add(
        :security_enabled,
        "cannot be false for a security group"
      )
    end

    if group_category == "Distribution" && security_enabled == true
      errors.add(
        :security_enabled,
        "cannot be true for a distribution group"
      )
    end
  end

  def validate_observation_timestamps
    if first_discovered_at &&
       last_discovered_at &&
       last_discovered_at < first_discovered_at

      errors.add(
        :last_discovered_at,
        "cannot precede first discovery"
      )
    end

    if last_successful_discovery_at &&
       last_discovered_at &&
       last_successful_discovery_at > last_discovered_at

      errors.add(
        :last_successful_discovery_at,
        "cannot follow the latest discovery observation"
      )
    end

    if first_discovered_at &&
       last_successful_discovery_at &&
       last_successful_discovery_at < first_discovered_at

      errors.add(
        :last_successful_discovery_at,
        "cannot precede first discovery"
      )
    end
  end

  def validate_successful_discovery
    return unless discovery_status == "Successful"

    %i[
      first_discovered_at
      last_discovered_at
      last_successful_discovery_at
    ].each do |attribute|
      if public_send(attribute).blank?
        errors.add(attribute, "is required after successful discovery")
      end
    end
  end

  def validate_membership_observations
    return unless membership_discovery_status == "Successful"

    if direct_member_count.nil?
      errors.add(
        :direct_member_count,
        "is required after successful membership discovery"
      )
    end

    if last_membership_discovery_at.blank?
      errors.add(
        :last_membership_discovery_at,
        "is required after successful membership discovery"
      )
    end
  end

  def validate_discovery_run_provenance
    return if directory_discovery_run_id.nil? &&
              directory_discovery_run.nil?

    run = directory_discovery_run

    if run.nil? || !run.persisted?
      errors.add(
        :directory_discovery_run,
        "must reference a persisted discovery run"
      )

      return
    end

    if run.directory_domain_id != directory_domain_id
      errors.add(
        :directory_discovery_run,
        "must belong to the same directory domain"
      )
    end

    unless run.discovery_type == "Groups" &&
           run.directory_forest_id == directory_domain.directory_forest_id
      errors.add(
        :directory_discovery_run,
        "must reference a Groups run in the same forest"
      )
    end
  end

  def validate_persistent_identity
    if will_save_change_to_directory_domain_id?
      errors.add(
        :directory_domain_id,
        "cannot change after registration"
      )
    end

    if will_save_change_to_ad_object_guid?
      errors.add(
        :ad_object_guid,
        "cannot change after registration"
      )
    end
  end
end
