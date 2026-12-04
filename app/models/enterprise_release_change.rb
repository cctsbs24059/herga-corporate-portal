class EnterpriseReleaseChange < ApplicationRecord
  belongs_to :enterprise_release
  belongs_to :change_request
  belongs_to :linked_by, class_name: "User"

  validates :change_request_id,
    uniqueness: { scope: :enterprise_release_id }

  validates :rationale, presence: true,
    length: { minimum: 10, maximum: 2000 }

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord,
      "Release change associations are immutable"
  end
end
