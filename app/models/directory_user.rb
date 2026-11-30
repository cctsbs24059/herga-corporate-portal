# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Stage 5f.2 - Enterprise Directory User Foundation
# ============================================================

class DirectoryUser < ApplicationRecord

  # Enterprise group membership relationships.
  has_many :directory_group_memberships,
           foreign_key: :member_directory_user_id,
           dependent: :restrict_with_error

  has_many :directory_groups,
           through: :directory_group_memberships,
           source: :directory_group

  STATUSES = [
    "Active",
    "Missing",
    "Retired"
  ].freeze

  DISCOVERY_STATUSES =
    DirectoryForest::DISCOVERY_STATUSES

  SID_FORMAT = /\AS-\d+(?:-\d+)+\z/i

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_domain,
             inverse_of: :directory_users

  belongs_to :directory_discovery_run,
             optional: true,
             inverse_of: :directory_users

  has_one :directory_forest,
          through: :directory_domain

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :ad_object_guid,
            presence: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            },
            uniqueness: {
              scope: :directory_domain_id
            }

  validates :object_sid,
            format: { with: SID_FORMAT },
            length: { maximum: 255 },
            allow_nil: true

  validates :sam_account_name,
            presence: true,
            length: { maximum: 256 }

  validates :distinguished_name,
            presence: true

  validates :user_principal_name,
            :email,
            length: { maximum: 1024 },
            allow_nil: true

  validates :given_name,
            :surname,
            :display_name,
            :department,
            :company,
            :job_title,
            :employee_id,
            :employee_number,
            :telephone_number,
            :mobile_number,
            :office,
            length: { maximum: 255 },
            allow_nil: true

  validates :initials,
            length: { maximum: 64 },
            allow_nil: true

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_status,
            inclusion: { in: DISCOVERY_STATUSES }

  validates :user_account_control,
            :computed_user_account_control,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            },
            allow_nil: true

  validate :validate_discovery_provenance

  # ==========================================================
  # INVENTORY SCOPES
  # ==========================================================

  scope :active_users, -> { where(status: "Active") }
  scope :missing_users, -> { where(status: "Missing") }
  scope :retired_users, -> { where(status: "Retired") }

  scope :enabled_accounts, -> { where(account_enabled: true) }
  scope :disabled_accounts, -> { where(account_enabled: false) }
  scope :unknown_account_state, -> { where(account_enabled: nil) }

  scope :locked_accounts, -> { where(account_locked: true) }
  scope :expired_accounts, -> { where(account_expired: true) }

  scope :successfully_discovered,
        -> { where(discovery_status: "Successful") }

  scope :ordered,
        -> { order(:display_name, :sam_account_name, :id) }

  # ==========================================================
  # INVENTORY STATE
  # ==========================================================

  def active?
    status == "Active"
  end

  def missing?
    status == "Missing"
  end

  def retired?
    status == "Retired"
  end

  # ==========================================================
  # ACCOUNT STATE
  # ==========================================================

  def enabled?
    account_enabled == true
  end

  def disabled?
    account_enabled == false
  end

  def account_state_known?
    !account_enabled.nil?
  end

  def locked?
    account_locked == true
  end

  def expired?
    account_expired == true
  end

  def account_status
    return "Disabled" if disabled?
    return "Locked" if locked?
    return "Expired" if expired?
    return "Enabled" if enabled?

    "Unknown"
  end

  # ==========================================================
  # PRESENTATION
  # ==========================================================

  def account_display_name
    display_name.presence ||
      user_principal_name.presence ||
      sam_account_name
  end

  def domain_qualified_username
    domain_name = directory_domain&.netbios_name.presence ||
                  directory_domain&.dns_name

    return sam_account_name if domain_name.blank?

    "#{domain_name}\\#{sam_account_name}"
  end

  private

  # ==========================================================
  # IDENTIFIER NORMALISATION
  # ==========================================================

  def normalise_identifiers
    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.object_sid =
      object_sid.to_s.strip.upcase.presence

    self.sam_account_name =
      sam_account_name.to_s.strip.presence

    self.user_principal_name =
      user_principal_name.to_s.strip.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence
  end

  # ==========================================================
  # DISCOVERY PROVENANCE INTEGRITY
  # ==========================================================

  def validate_discovery_provenance
    return if directory_discovery_run.nil?
    return if directory_domain.nil?

    run = directory_discovery_run

    unless run.discovery_type == "Users"
      errors.add(
        :directory_discovery_run,
        "must be a Users discovery execution"
      )
    end

    if run.directory_forest_id != directory_domain.directory_forest_id
      errors.add(
        :directory_discovery_run,
        "must belong to the same directory forest"
      )
    end

    if run.directory_domain_id != directory_domain_id
      errors.add(
        :directory_discovery_run,
        "must belong to the same directory domain"
      )
    end
  end
end
