class CyberScanTarget < ApplicationRecord
  belongs_to :cyber_scanner
  belongs_to :cmdb_configuration_item
  belongs_to :authorised_by, class_name: "User"

  validates :cmdb_configuration_item_id,
            uniqueness: { scope: :cyber_scanner_id }

  validates :rationale, presence: true,
            length: { minimum: 10, maximum: 20_000 }

  scope :active, -> { where(active: true) }

  before_destroy { throw :abort }
end
