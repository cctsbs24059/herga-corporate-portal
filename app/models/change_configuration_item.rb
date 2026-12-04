class ChangeConfigurationItem < ApplicationRecord
  belongs_to :change_request
  belongs_to :cmdb_configuration_item

  validates :cmdb_configuration_item_id,
    uniqueness: { scope: :change_request_id }

  validates :description,
    presence: true,
    length: { minimum: 10, maximum: 2000 }
end
