# frozen_string_literal: true

class DirectorySite < ApplicationRecord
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

  has_many :directory_domain_controllers,
           inverse_of: :directory_site,
           dependent: :restrict_with_error

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :normalise_identifiers

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :name,
            presence: true,
            length: { maximum: 255 },
            uniqueness: {
              scope: :directory_forest_id,
              case_sensitive: false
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

  validate :prevent_forest_reassignment

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :ordered, -> {
    order(:name, :id)
  }

  scope :active_sites, -> {
    where(status: "Active")
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def display_label
    display_name.presence || name
  end

  def active?
    status == "Active"
  end

  def retired?
    status == "Retired"
  end

  def discovery_successful?
    discovery_status == "Successful"
  end

  # ==========================================================
  # INVENTORY METHODS
  # ==========================================================

  def domain_controller_count
    directory_domain_controllers.count
  end

  def active_domain_controller_count
    directory_domain_controllers
      .active_controllers
      .count
  end

  def global_catalog_count
    directory_domain_controllers
      .global_catalogs
      .count
  end

  def read_only_domain_controller_count
    directory_domain_controllers
      .read_only_controllers
      .count
  end

  def domain_count
    directory_domain_controllers
      .distinct
      .count(:directory_domain_id)
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def normalise_identifiers
    self.name = name.to_s.strip

    self.display_name =
      display_name.to_s.strip.presence

    self.distinguished_name =
      distinguished_name.to_s.strip.presence

    self.ad_object_guid =
      ad_object_guid.to_s.strip.downcase.presence

    self.location =
      location.to_s.strip.presence
  end

  def prevent_forest_reassignment
    return unless persisted?
    return unless will_save_change_to_directory_forest_id?
    return unless directory_domain_controllers.exists?

    errors.add(
      :directory_forest,
      "cannot be changed while domain controllers are associated"
    )
  end
end
