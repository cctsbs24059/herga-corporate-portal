class CyberPatch < ApplicationRecord
  SEVERITIES = %w[Low Medium High Critical].freeze

  belongs_to :registered_by, class_name: "User"

  has_many :cyber_patch_exposures,
    dependent: :restrict_with_exception

  has_many :cyber_patch_events,
    dependent: :restrict_with_exception

  validates :reference, :vendor, :product,
    presence: true, length: { maximum: 200 }

  validates :reference, uniqueness: {
    scope: [ :vendor, :product ]
  }

  validates :title, presence: true,
    length: { maximum: 250 }

  validates :description, :applicability,
    length: { in: 10..20_000 }

  validates :severity, inclusion: { in: SEVERITIES }
  validates :released_on, presence: true

  before_validation do
    self.reference = reference.to_s.strip.upcase
    self.vendor = vendor.to_s.strip.downcase
    self.product = product.to_s.strip.downcase
  end

  before_update { throw :abort }
  before_destroy { throw :abort }
end
