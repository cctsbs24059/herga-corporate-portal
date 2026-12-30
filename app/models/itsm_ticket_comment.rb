class ItsmTicketComment < ApplicationRecord
  VISIBILITIES = %w[Public Internal].freeze

  belongs_to :itsm_ticket
  belongs_to :author, class_name: "User"

  validates :body, presence: true, length: { maximum: 20000 }

  validates :visibility,
            inclusion: { in: VISIBILITIES }

  before_update :prevent_mutation
  before_destroy :prevent_mutation

  private

  def prevent_mutation
    raise ActiveRecord::ReadOnlyRecord, "Comment history is append-only"
  end
end
