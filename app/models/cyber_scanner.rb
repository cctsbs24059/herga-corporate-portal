class CyberScanner < ApplicationRecord
  PROVIDERS = %w[
    Generic Nessus Greenbone Microsoft Other
  ].freeze

  belongs_to :registered_by, class_name: "User"

  has_many :cyber_scan_targets,
           dependent: :restrict_with_exception
  has_many :cyber_assessment_runs,
           dependent: :restrict_with_exception
  has_many :cyber_assessment_events,
           dependent: :restrict_with_exception

  validates :code, presence: true, uniqueness: true,
            format: { with: /\A[A-Z0-9_-]+\z/ },
            length: { maximum: 80 }

  validates :name, presence: true,
            length: { maximum: 200 }

  validates :provider, inclusion: { in: PROVIDERS }

  validates :description, presence: true,
            length: { maximum: 20_000 }

  scope :active, -> { where(active: true) }

  before_validation do
    self.code = code.to_s.strip.upcase
  end

  before_destroy { throw :abort }
end
