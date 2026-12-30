# frozen_string_literal: true

require "securerandom"

class DirectoryDiscoveryRun < ApplicationRecord
  STATUSES = [
    "Pending",
    "Running",
    "Successful",
    "Partial",
    "Failed",
    "Cancelled"
  ].freeze

  ACTIVE_STATUSES = [
    "Pending",
    "Running"
  ].freeze

  TERMINAL_STATUSES = [
    "Successful",
    "Partial",
    "Failed",
    "Cancelled"
  ].freeze

  DISCOVERY_TYPES = [
    "Full",
    "Forest",
    "Domains",
    "Domain Controllers",
    "Sites",
    "Trusts",
    "Subnets",
    "Infrastructure",
    "Users",
    "Groups"
  ].freeze

  TRIGGER_TYPES = [
    "Manual",
    "Scheduled",
    "System"
  ].freeze

  COUNTER_ATTRIBUTES = %w[
    forests_discovered
    domains_discovered
    domain_controllers_discovered
    sites_discovered
    trusts_discovered
    subnets_discovered
    users_discovered
    groups_discovered
    direct_memberships_discovered
    primary_memberships_discovered
    memberships_created
    memberships_updated
    memberships_unchanged
    objects_created
    objects_updated
    objects_unchanged
    objects_failed
    warning_count
    error_count
  ].freeze

  class InvalidTransition < StandardError; end

  # ==========================================================
  # ASSOCIATIONS
  # ==========================================================

  belongs_to :directory_forest

  belongs_to :directory_domain,
             optional: true

  belongs_to :initiated_by,
             class_name: "User",
             optional: true

  has_many :directory_discovery_events,
           inverse_of: :directory_discovery_run,
           dependent: :restrict_with_error

  has_many :directory_users,
           inverse_of: :directory_discovery_run,
           dependent: :restrict_with_error

  has_many :directory_group_memberships,
           dependent: :restrict_with_error

  has_many :directory_groups,
           inverse_of: :directory_discovery_run,
           dependent: :restrict_with_error

  # ==========================================================
  # CALLBACKS
  # ==========================================================

  before_validation :assign_execution_token,
                    on: :create

  # ==========================================================
  # VALIDATIONS
  # ==========================================================

  validates :execution_token,
            presence: true,
            uniqueness: true,
            format: {
              with: DirectoryForest::GUID_FORMAT
            }

  validates :status,
            inclusion: { in: STATUSES }

  validates :discovery_type,
            inclusion: { in: DISCOVERY_TYPES }

  validates :trigger_type,
            inclusion: { in: TRIGGER_TYPES }

  validates(*COUNTER_ATTRIBUTES,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            })

  validate :validate_domain_forest
  validate :validate_execution_timestamps
  validate :validate_lifecycle
  validate :prevent_overlapping_execution
  validate :validate_status_transition
  validate :prevent_identity_changes

  # ==========================================================
  # SCOPES
  # ==========================================================

  scope :recent, -> {
    order(created_at: :desc, id: :desc)
  }

  scope :active_runs, -> {
    where(status: ACTIVE_STATUSES)
  }

  scope :pending_runs, -> {
    where(status: "Pending")
  }

  scope :running_runs, -> {
    where(status: "Running")
  }

  scope :completed_runs, -> {
    where(status: TERMINAL_STATUSES)
  }

  scope :successful_runs, -> {
    where(status: "Successful")
  }

  scope :failed_runs, -> {
    where(status: "Failed")
  }

  scope :partial_runs, -> {
    where(status: "Partial")
  }

  scope :cancelled_runs, -> {
    where(status: "Cancelled")
  }

  # ==========================================================
  # STATUS METHODS
  # ==========================================================

  def pending?
    status == "Pending"
  end

  def running?
    status == "Running"
  end

  def successful?
    status == "Successful"
  end

  def partial?
    status == "Partial"
  end

  def failed?
    status == "Failed"
  end

  def cancelled?
    status == "Cancelled"
  end

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  def completed?
    TERMINAL_STATUSES.include?(status)
  end

  def display_label
    "#{discovery_type} discovery - #{directory_forest.name}"
  end

  def discovery_scope
    directory_domain&.dns_name ||
      directory_forest.name
  end

  # ==========================================================
  # EXECUTION LIFECYCLE
  # ==========================================================

  def start!
    with_lock do
      ensure_status!("Pending")

      now = Time.current

      update!(
        status: "Running",
        started_at: now,
        heartbeat_at: now
      )

      record_event!(
        severity: "Information",
        event_type: "Lifecycle",
        message: "Directory discovery started"
      )
    end

    self
  end

  def heartbeat!
    with_lock do
      ensure_status!("Running")

      update!(heartbeat_at: Time.current)
    end

    self
  end

  def succeed!(summary: nil)
    with_lock do
      ensure_status!("Running")

      if error_count.positive? || objects_failed.positive?
        raise InvalidTransition,
              "A discovery with recorded failures cannot be marked successful"
      end

      finish_execution!(
        status: "Successful",
        summary: summary,
        severity: "Success",
        message: "Directory discovery completed successfully"
      )
    end

    self
  end

  def partial!(summary: nil)
    with_lock do
      ensure_status!("Running")

      finish_execution!(
        status: "Partial",
        summary: summary,
        severity: "Warning",
        message: "Directory discovery completed with partial results"
      )
    end

    self
  end

  def fail!(error_message:)
    with_lock do
      ensure_status!("Running")

      update!(
        error_message: error_message.to_s
      )

      finish_execution!(
        status: "Failed",
        summary: "Directory discovery failed",
        severity: "Error",
        message: "Directory discovery failed"
      )
    end

    self
  end

  def cancel!(reason:)
    with_lock do
      ensure_status!("Pending", "Running")

      now = Time.current

      update!(
        status: "Cancelled",
        completed_at: now,
        heartbeat_at: now,
        cancellation_reason: reason.to_s
      )

      record_event!(
        severity: "Warning",
        event_type: "Cancellation",
        message: "Directory discovery cancelled"
      )
    end

    self
  end

  # ==========================================================
  # DISCOVERY COUNTERS
  # ==========================================================

  def increment_counter!(attribute, amount = 1)
    attribute = attribute.to_s

    unless COUNTER_ATTRIBUTES.include?(attribute)
      raise ArgumentError,
            "Unsupported discovery counter"
    end

    unless amount.is_a?(Integer) && amount.positive?
      raise ArgumentError,
            "Counter increment must be a positive integer"
    end

    with_lock do
      ensure_status!("Running")

      update!(
        attribute => public_send(attribute) + amount
      )
    end

    self
  end

  def total_discovered
    forests_discovered +
      domains_discovered +
      domain_controllers_discovered +
      sites_discovered +
      trusts_discovered +
      subnets_discovered +
      users_discovered + groups_discovered
  end

  def total_processed
    objects_created +
      objects_updated +
      objects_unchanged +
      objects_failed
  end

  # ==========================================================
  # EVENT MANAGEMENT
  # ==========================================================

  def record_event!(
    severity:,
    event_type:,
    message:,
    directory_domain: nil,
    object_type: nil,
    object_identifier: nil,
    details: {}
  )
    with_lock do
      event = directory_discovery_events.create!(
        directory_domain: directory_domain,
        severity: severity,
        event_type: event_type,
        message: message,
        object_type: object_type,
        object_identifier: object_identifier,
        details: details,
        occurred_at: Time.current
      )

      case severity
      when "Warning"
        update!(warning_count: warning_count + 1)
      when "Error"
        update!(error_count: error_count + 1)
      end

      event
    end
  end

  # ==========================================================
  # EXECUTION METRICS
  # ==========================================================

  def duration_seconds
    return unless started_at

    finish_time = completed_at || Time.current

    [ (finish_time - started_at).round, 0 ].max
  end

  def duration_display
    seconds = duration_seconds

    return "Not started" if seconds.nil?

    hours, remainder = seconds.divmod(3600)
    minutes, seconds = remainder.divmod(60)

    format(
      "%02dh %02dm %02ds",
      hours,
      minutes,
      seconds
    )
  end

  def stale?(threshold: 10.minutes)
    return false unless running?

    reference_time = heartbeat_at || started_at

    reference_time.present? &&
      reference_time < threshold.ago
  end

  # ==========================================================
  # PRIVATE METHODS
  # ==========================================================

  private

  def assign_execution_token
    self.execution_token ||= SecureRandom.uuid
  end

  def ensure_status!(*allowed_statuses)
    return if allowed_statuses.include?(status)

    raise InvalidTransition,
          "Invalid discovery transition from #{status}"
  end

  def finish_execution!(status:, summary:, severity:, message:)
    now = Time.current

    update!(
      status: status,
      completed_at: now,
      heartbeat_at: now,
      summary: summary
    )

    record_event!(
      severity: severity,
      event_type: "Lifecycle",
      message: message
    )
  end

  def validate_domain_forest
    return if directory_domain.blank?
    return if directory_forest.blank?

    if directory_domain.directory_forest != directory_forest
      errors.add(
        :directory_domain,
        "must belong to the selected directory forest"
      )
    end
  end

  def validate_execution_timestamps
    return unless started_at && completed_at

    if completed_at < started_at
      errors.add(
        :completed_at,
        "cannot precede the start time"
      )
    end
  end

  def validate_lifecycle
    case status
    when "Pending"
      if started_at.present? || completed_at.present?
        errors.add(
          :base,
          "Pending discovery cannot have execution timestamps"
        )
      end

    when "Running"
      errors.add(:started_at, "is required") if started_at.blank?

      if completed_at.present?
        errors.add(
          :completed_at,
          "must be absent while discovery is running"
        )
      end

    when "Successful", "Partial", "Failed"
      errors.add(:started_at, "is required") if started_at.blank?

      errors.add(:completed_at, "is required") if completed_at.blank?

    when "Cancelled"
      errors.add(:completed_at, "is required") if completed_at.blank?
    end
  end

  def prevent_overlapping_execution
    return unless active?
    return if directory_forest_id.blank?

    existing_runs = self.class.active_runs.where(
      directory_forest_id: directory_forest_id
    )

    if persisted?
      existing_runs = existing_runs.where.not(id: id)
    end

    if existing_runs.exists?
      errors.add(
        :base,
        "An active discovery already exists for this forest"
      )
    end
  end

  def validate_status_transition
    if new_record?
      unless pending?
        errors.add(
          :status,
          "must initially be Pending"
        )
      end

      return
    end

    return unless will_save_change_to_status?

    previous_status = status_in_database

    allowed = {
      "Pending" => [ "Running", "Cancelled" ],
      "Running" => TERMINAL_STATUSES
    }.fetch(previous_status, [])

    unless allowed.include?(status)
      errors.add(
        :status,
        "cannot transition from #{previous_status} to #{status}"
      )
    end
  end

  def prevent_identity_changes
    return unless persisted?

    attributes = %w[
      execution_token
      directory_forest_id
      directory_domain_id
      initiated_by_id
      discovery_type
      trigger_type
    ]

    attributes.each do |attribute|
      next unless will_save_change_to_attribute?(attribute)

      errors.add(
        attribute,
        "cannot be changed after registration"
      )
    end
  end
end
