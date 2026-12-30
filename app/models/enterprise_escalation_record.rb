class EnterpriseEscalationRecord < ApplicationRecord
  STATUSES = %w[PendingReview Linked Withdrawn].freeze

  belongs_to :enterprise_escalation_policy
  belongs_to :enterprise_monitoring_alert
  belongs_to :cmdb_configuration_item
  belongs_to :itsm_ticket, optional: true
  belongs_to :registered_by, class_name: "User"

  has_many :enterprise_escalation_events,
    dependent: :restrict_with_exception

  validates :enterprise_monitoring_alert_id,
    uniqueness: { scope: :enterprise_escalation_policy_id }

  validates :status, inclusion: { in: STATUSES }

  validates :rationale,
    length: { minimum: 10, maximum: 20_000 }

  validates :evaluated_at, presence: true

  validate :configuration_item_matches_alert
  validate :linked_ticket_required

  before_destroy { throw :abort }

  private

  def configuration_item_matches_alert
    return unless enterprise_monitoring_alert

    target = enterprise_monitoring_alert
      .enterprise_alert_rule
      .enterprise_monitoring_target

    unless target.cmdb_configuration_item_id ==
        cmdb_configuration_item_id
      errors.add(:cmdb_configuration_item, "does not match alert")
    end
  end

  def linked_ticket_required
    return unless status == "Linked"

    if itsm_ticket_id.nil? || linked_at.nil?
      errors.add(:base, "Linked ticket evidence required")
    end
  end
end
