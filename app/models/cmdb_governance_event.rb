class CmdbGovernanceEvent < ApplicationRecord
  SUBJECT_TYPES = %w[
    CmdbConfigurationItem
    CmdbBusinessService
    CmdbServiceDependency
  ].freeze

  belongs_to :actor, class_name: "User"

  validates :subject_type,
            inclusion: { in: SUBJECT_TYPES }

  validates :subject_id,
            numericality: {
              only_integer: true,
              greater_than: 0
            }

  validates :action,
            presence: true,
            length: { maximum: 100 }

  validates :rationale,
            presence: true,
            length: { minimum: 10, maximum: 2000 }

  validates :occurred_at, presence: true

  validate :audit_values_are_objects

  before_update :prevent_modification
  before_destroy :prevent_modification

  scope :recent, -> {
    order(occurred_at: :desc, id: :desc)
  }

  def subject
    return unless SUBJECT_TYPES.include?(subject_type)

    subject_type.constantize.find_by(id: subject_id)
  end

  private

  def audit_values_are_objects
    errors.add(:previous_values, "must be an object") unless
      previous_values.is_a?(Hash)

    errors.add(:new_values, "must be an object") unless
      new_values.is_a?(Hash)
  end

  def prevent_modification
    raise ActiveRecord::ReadOnlyRecord,
          "Governance audit evidence is append-only"
  end
end
