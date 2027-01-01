# frozen_string_literal: true

class CorporateAnnouncement < ApplicationRecord
  CATEGORIES = [ "Corporate", "IT Maintenance", "Security", "HR", "General" ].freeze
  PRIORITIES = %w[Normal Important Urgent Critical].freeze
  AUDIENCES = { "everyone" => "All portal users" }.merge(
    PortalAuthorization::ROLES.to_h { |role| [ role.to_s, role.to_s.humanize.titleize ] }
  ).freeze
  SNAPSHOT = %w[title body category priority audience requires_acknowledgement published_at expires_at archived_at].freeze

  has_many :events, class_name: "CorporateAnnouncementEvent", dependent: :restrict_with_exception
  has_many :receipts, class_name: "CorporateAnnouncementReceipt", dependent: :restrict_with_exception

  normalizes :title, :body, with: ->(value) { value.strip }
  validates :title, presence: true, length: { maximum: 150 }
  validates :body, presence: true, length: { maximum: 10_000 }
  validates :category, inclusion: { in: CATEGORIES }
  validates :priority, inclusion: { in: PRIORITIES }
  validates :audience, inclusion: { in: AUDIENCES.keys }
  validate :valid_window

  # Use one instant per request. No scheduler or mail job changes publication state.
  def self.visible_to(roles, at: Time.current)
    audience_roles = Array(roles) & PortalAuthorization::ROLES
    return none unless PortalAuthorization.allowed?(roles: audience_roles, permission: :portal_read)

    where(archived_at: nil, audience: [ "everyone", *audience_roles.map(&:to_s) ])
      .where("published_at <= ? AND (expires_at IS NULL OR expires_at > ?)", at, at)
      .order(Arel.sql("CASE priority WHEN 'Critical' THEN 0 WHEN 'Urgent' THEN 1 WHEN 'Important' THEN 2 ELSE 3 END"))
      .order(published_at: :desc, id: :desc)
  end

  def self.receipts_for(user, items)
    CorporateAnnouncementReceipt.where(user: user, corporate_announcement_id: items.map(&:id))
      .pluck(:corporate_announcement_id, :revision).to_set
  end

  def status(at = Time.current)
    return "Archived" if archived_at
    return "Draft" unless published_at
    return "Scheduled" if published_at > at
    return "Expired" if expires_at && expires_at <= at

    "Live"
  end

  def record_revision!(actor, action)
    events.create!(actor: actor, action: action, revision: lock_version,
      snapshot: attributes.slice(*SNAPSHOT))
  end

  private

  def valid_window
    if published_at && expires_at && expires_at <= published_at
      errors.add(:expires_at, "must be later than publication")
    end
    if expires_at && expires_at <= Time.current && !archived_at
      errors.add(:expires_at, "must be in the future")
    end
  end
end
