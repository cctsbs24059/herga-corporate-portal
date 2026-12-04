class ChangePlan < ApplicationRecord
  belongs_to :change_request

  validates :change_request_id, uniqueness: true

  validates :implementation_plan, :test_plan,
    :rollback_plan, :success_criteria,
    presence: true,
    length: { minimum: 10, maximum: 20_000 }
end
