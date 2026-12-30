class ItsmServiceCatalogueItem < ApplicationRecord
  STATUSES = %w[Draft Published Retired].freeze

  belongs_to :cmdb_business_service, optional: true
  belongs_to :itsm_assignment_group, optional: true

  validates :code, :name, :description, presence: true
  validates :code, uniqueness: true
  validates :status, inclusion: { in: STATUSES }

  validate :publication_readiness

  scope :published, -> { where(status: "Published") }

  private

  def publication_readiness
    return unless status == "Published"

    unless itsm_assignment_group&.active?
      errors.add(:itsm_assignment_group, "must be active")
    end
  end
end
