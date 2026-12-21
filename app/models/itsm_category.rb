class ItsmCategory < ApplicationRecord
  TICKET_TYPES = %w[Incident ServiceRequest Problem].freeze

  belongs_to :parent,
             class_name: "ItsmCategory",
             optional: true

  has_many :children,
           class_name: "ItsmCategory",
           foreign_key: :parent_id,
           dependent: :restrict_with_exception

  validates :code, :name, presence: true
  validates :code, uniqueness: true
  validates :ticket_type, inclusion: { in: TICKET_TYPES }

  validate :valid_parent

  scope :active, -> { where(active: true) }

  private

  def valid_parent
    return unless parent

    if parent.ticket_type != ticket_type
      errors.add(:parent, "must have the same ticket type")
    end

    visited = [ id ].compact
    ancestor = parent

    while ancestor
      if ancestor.equal?(self) ||
         (ancestor.id && visited.include?(ancestor.id))
        errors.add(:parent, "creates a category cycle")
        break
      end

      visited << ancestor.id if ancestor.id
      ancestor = ancestor.parent
    end
  end
end
