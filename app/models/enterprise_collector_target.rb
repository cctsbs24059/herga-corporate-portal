class EnterpriseCollectorTarget < ApplicationRecord
  belongs_to :enterprise_monitoring_collector
  belongs_to :enterprise_monitoring_target
  belongs_to :authorised_by, class_name: "User"

  validates :rationale, length: { in: 10..20000 }

  validates :enterprise_monitoring_target_id,
    uniqueness: { scope: :enterprise_monitoring_collector_id }

  before_destroy { throw :abort }
end
