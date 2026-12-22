# frozen_string_literal: true

class DirectoryDiscoveryEvent < ApplicationRecord
  SEVERITIES = [
    "Information",
    "Success",
    "Warning",
    "Error"
  ].freeze

  EVENT_TYPES = [
    "Lifecycle",
    "Connection",
    "Discovery",
    "Creation",
    "Update",
    "Unchanged",
    "Validation",
    "Failure",
    "Cancellation"
  ].freeze

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_discovery_run,
             inverse_of: :directory_discovery_events

  belongs_to :directory_domain,
             optional: true

  delegate :directory_forest,
           to: :directory_discovery_run,
           allow_nil: true

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :assign_occurred_at,
                    on: :create

  before_validation :normalise_attributes

  before_update :prevent_modification
  before_destroy :prevent_deletion

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :severity,
            inclusion: { in: SEVERITIES }

  validates :event_type,
            inclusion: { in: EVENT_TYPES }

  validates :message,
            presence: true,
            length: { maximum: 4000 }

  validates :object_type,
            length: { maximum: 255 },
            allow_blank: true

  validates :object_identifier,
            length: { maximum: 255 },
            allow_blank: true

  validates :occurred_at,
            presence: true

  validate :validate_domain_forest
  validate :validate_details

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :chronological, -> {
    order(:occurred_at, :id)
  }

  scope :recent, -> {
    order(occurred_at: :desc, id: :desc)
  }

  scope :information_events, -> {
    where(severity: "Information")
  }

  scope :success_events, -> {
    where(severity: "Success")
  }

  scope :warning_events, -> {
    where(severity: "Warning")
  }

  scope :error_events, -> {
    where(severity: "Error")
  }

  scope :lifecycle_events, -> {
    where(event_type: "Lifecycle")
  }

  scope :connection_events, -> {
    where(event_type: "Connection")
  }

  # ==========================================================
  # DISPLAY AND STATUS METHODS
  # ==========================================================

  def information?
    severity == "Information"
  end

  def success?
    severity == "Success"
  end

  def warning?
    severity == "Warning"
  end

  def error?
    severity == "Error"
  end

  def lifecycle_event?
    event_type == "Lifecycle"
  end

  def display_label
    "#{severity} - #{event_type}"
  end

  def object_label
    [
      object_type,
      object_identifier
    ].compact.join(": ").presence
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def assign_occurred_at
    self.occurred_at ||= Time.current
  end

  def normalise_attributes
    self.message =
      message.to_s.strip

    self.object_type =
      object_type.to_s.strip.presence

    self.object_identifier =
      object_identifier.to_s.strip.presence
  end

  def validate_domain_forest
    return if directory_domain.blank?
    return if directory_discovery_run.blank?

    if directory_domain.directory_forest_id !=
       directory_discovery_run.directory_forest_id

      errors.add(
        :directory_domain,
        "must belong to the discovery forest"
      )
    end
  end

  def validate_details
    return if details.is_a?(Hash)

    errors.add(
      :details,
      "must be a JSON object"
    )
  end

  def prevent_modification
    errors.add(
      :base,
      "Directory discovery events cannot be modified"
    )

    throw(:abort)
  end

  def prevent_deletion
    errors.add(
      :base,
      "Directory discovery events cannot be deleted"
    )

    throw(:abort)
  end
end
