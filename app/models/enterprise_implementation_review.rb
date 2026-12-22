class EnterpriseImplementationReview < ApplicationRecord
  OUTCOMES = %w[Implemented Deployed Failed RolledBack].freeze
  OBJECTIVES = %w[Met PartiallyMet NotMet].freeze
  IMPACTS = %w[None Minor Major Critical Unknown].freeze

  belongs_to :change_request, optional: true
  belongs_to :enterprise_release, optional: true
  belongs_to :reviewed_by, class_name: "User"

  has_one :enterprise_governance_closure,
    dependent: :restrict_with_exception

  validates :operational_outcome, inclusion: { in: OUTCOMES }
  validates :objective_result, inclusion: { in: OBJECTIVES }
  validates :service_impact, inclusion: { in: IMPACTS }

  validates :summary, :verification_evidence,
    :lessons_learned, :corrective_actions,
    :recovery_disposition,
    presence: true,
    length: { minimum: 10, maximum: 20000 }

  validates :reviewed_at, presence: true

  validate :validate_subject

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  scope :recent, -> { order(reviewed_at: :desc, id: :desc) }

  def subject
    change_request || enterprise_release
  end

  private

  def validate_subject
    unless [ change_request, enterprise_release ].compact.size == 1
      errors.add(:base, "Exactly one review subject is required")
      return
    end

    allowed = change_request ?
      %w[Implemented Failed RolledBack] :
      %w[Deployed Failed RolledBack]

    unless allowed.include?(operational_outcome) &&
           subject.status == operational_outcome
      errors.add(:operational_outcome, "does not match current outcome")
    end
  end

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Implementation reviews are append-only"
  end
end
