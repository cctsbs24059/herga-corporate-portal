class EnterpriseMonitoringProfile < ApplicationRecord
  TYPES = %w[Connectivity Availability Telemetry ServiceHealth].freeze

  belongs_to :registered_by, class_name: "User"
  belongs_to :approved_by, class_name: "User", optional: true

  has_many :enterprise_monitoring_targets,
           dependent: :restrict_with_exception

  has_many :enterprise_monitoring_events,
           dependent: :restrict_with_exception

  before_validation do
    self.code = code.to_s.strip.upcase
  end

  validates :code, presence: true, uniqueness: true,
            length: { maximum: 80 },
            format: { with: /\A[A-Z0-9_-]+\z/ }

  validates :name, presence: true, length: { maximum: 200 }
  validates :description, length: { in: 10..20_000 }
  validates :monitoring_type, inclusion: { in: TYPES }

  validates :maximum_age_seconds,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 60,
              less_than_or_equal_to: 86_400
            }

  validate :independent_approval

  scope :active, -> { where(active: true) }

  before_destroy { throw :abort }

  private

  def independent_approval
    return unless active?

    if approved_by_id.blank? || approved_at.blank? ||
       approved_by_id == registered_by_id
      errors.add(:base, "Independent approval required")
    end
  end
end
