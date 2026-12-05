# frozen_string_literal: true

class GrcRiskCategory < ApplicationRecord
  has_many :grc_risks, dependent: :restrict_with_error
  has_many :grc_risk_appetites, dependent: :restrict_with_error

  validates :code, presence: true, uniqueness: true,
                   length: { maximum: 50 }
  validates :name, presence: true,
                   length: { maximum: 200 }
  validates :description, presence: true

  scope :active, -> { where(active: true) }
end
