# frozen_string_literal: true

require "digest"

class DirectoryGroupMembership < ApplicationRecord
  MEMBERSHIP_TYPES = %w[Direct Primary].freeze

  MEMBER_TYPES = [
    "User",
    "Group",
    "Computer",
    "Foreign Security Principal",
    "Other",
    "Unknown"
  ].freeze

  RESOLUTION_STATUSES = %w[
    Resolved Unresolved Ambiguous
  ].freeze

  STATUSES = %w[Active Missing].freeze

  belongs_to :directory_discovery_run, optional: true

  validate :validate_run_provenance

  belongs_to :directory_group,
             inverse_of: :directory_group_memberships

  belongs_to :member_directory_user,
             class_name: "DirectoryUser",
             optional: true

  belongs_to :member_directory_group,
             class_name: "DirectoryGroup",
             optional: true

  belongs_to :member_directory_domain,
             class_name: "DirectoryDomain",
             optional: true

  has_one :directory_domain,
          through: :directory_group

  validates :member_distinguished_name,
            presence: true

  validates :identity_key,
            presence: true,
            format: { with: /\A[0-9a-f]{64}\z/ },
            uniqueness: {
              scope: [
                :directory_group_id,
                :membership_type
              ]
            }

  validates :membership_type,
            inclusion: { in: MEMBERSHIP_TYPES }

  validates :member_type,
            inclusion: { in: MEMBER_TYPES }

  validates :resolution_status,
            inclusion: { in: RESOLUTION_STATUSES }

  validates :status,
            inclusion: { in: STATUSES }

  validates :first_discovered_at,
            :last_discovered_at,
            presence: true

  validates :member_object_sid,
            length: { maximum: 255 },
            format: {
              with: /\AS-1-[0-9]+(?:-[0-9]+)+\z/
            },
            allow_nil: true

  validate :validate_observation_order
  validate :validate_resolution
  validate :validate_member_domain
  validate :validate_member_forest
  validate :validate_persistent_identity, on: :update

  scope :active, -> { where(status: "Active") }
  scope :missing, -> { where(status: "Missing") }

  scope :direct, -> {
    where(membership_type: "Direct")
  }

  scope :primary, -> {
    where(membership_type: "Primary")
  }

  scope :resolved, -> {
    where(resolution_status: "Resolved")
  }

  scope :unresolved, -> {
    where(resolution_status: "Unresolved")
  }

  scope :ambiguous, -> {
    where(resolution_status: "Ambiguous")
  }

  scope :nested_groups, -> {
    resolved.where(member_type: "Group")
  }

  scope :user_memberships, -> {
    resolved.where(member_type: "User")
  }

  def self.identity_key_for(distinguished_name)
    unless distinguished_name.is_a?(String) &&
           distinguished_name.valid_encoding? &&
           distinguished_name.present?

      raise ArgumentError, "Invalid member distinguished name"
    end

    Digest::SHA256.hexdigest(
      distinguished_name.downcase
    )
  end

  def resolved?
    resolution_status == "Resolved"
  end

  def nested_group?
    resolved? && member_type == "Group"
  end

  def primary?
    membership_type == "Primary"
  end

  def cross_domain?
    return false unless member_directory_domain_id

    directory_group.directory_domain_id !=
      member_directory_domain_id
  end

  private

  def validate_observation_order
    return unless first_discovered_at &&
                  last_discovered_at

    if last_discovered_at < first_discovered_at
      errors.add(
        :last_discovered_at,
        "cannot precede first discovery"
      )
    end
  end

  def validate_resolution
    user = member_directory_user
    group = member_directory_group

    if user && group
      errors.add(:base, "Multiple resolved members")
      return
    end

    if resolved?
      valid =
        (member_type == "User" && user && !group) ||
        (member_type == "Group" && group && !user)

      unless valid
        errors.add(
          :resolution_status,
          "requires a matching persistent identity"
        )
      end
    elsif user || group
      errors.add(
        :resolution_status,
        "cannot retain a resolved identity"
      )
    end
  end

  def validate_member_domain
    member =
      member_directory_user || member_directory_group

    return unless member

    unless member.directory_domain_id ==
           member_directory_domain_id

      errors.add(
        :member_directory_domain,
        "does not match the resolved identity"
      )
    end

    unless member_object_guid == member.ad_object_guid
      errors.add(
        :member_object_guid,
        "does not match the resolved identity"
      )
    end

    unless member_object_sid == member.object_sid
      errors.add(
        :member_object_sid,
        "does not match the resolved identity"
      )
    end
  end

  def validate_run_provenance
    return if directory_discovery_run_id.nil? &&
              directory_discovery_run.nil?

    run = directory_discovery_run
    domain = directory_group&.directory_domain

    unless run&.persisted? &&
           domain &&
           run.discovery_type == "Groups" &&
           run.directory_domain_id == domain.id &&
           run.directory_forest_id == domain.directory_forest_id
      errors.add(
        :directory_discovery_run,
        "must reference a Groups run in the owning domain"
      )
    end
  end

  def validate_member_forest
    return unless directory_group &&
                  member_directory_domain

    owner_forest = directory_group.directory_domain.directory_forest_id

    member_forest = member_directory_domain.directory_forest_id

    unless owner_forest == member_forest
      errors.add(
        :member_directory_domain,
        "must belong to the same registered forest"
      )
    end
  end

  def validate_persistent_identity
    protected_attributes = %w[
      directory_group_id
      membership_type
      identity_key
      first_discovered_at
    ]

    protected_attributes.each do |attribute|
      if will_save_change_to_attribute?(attribute)
        errors.add(attribute, "cannot be changed")
      end
    end
  end
end
