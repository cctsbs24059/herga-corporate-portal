class EnterpriseEscalationEvent < ApplicationRecord
  belongs_to :enterprise_escalation_policy

  belongs_to :enterprise_escalation_record,
    optional: true

  belongs_to :actor, class_name: "User"

  validates :action, :occurred_at, presence: true

  validates :rationale,
    length: { minimum: 10, maximum: 20_000 }

  validate :matching_policy

  before_update do
    raise ActiveRecord::ReadOnlyRecord,
      "Escalation events are immutable"
  end

  before_destroy do
    raise ActiveRecord::ReadOnlyRecord,
      "Escalation events are immutable"
  end

  private

  def matching_policy
    return unless enterprise_escalation_record

    unless enterprise_escalation_record
        .enterprise_escalation_policy_id ==
        enterprise_escalation_policy_id
      errors.add(:base, "Escalation policy mismatch")
    end
  end
end
