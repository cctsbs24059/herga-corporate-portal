# frozen_string_literal: true

class GrcRiskTreatment < ApplicationRecord
  belongs_to :grc_risk
  belongs_to :assigned_to, class_name: "User"

  validates :strategy, inclusion: {
    in: %w[Avoid Mitigate Transfer Accept]
  }

  validates :status, inclusion: {
    in: %w[Planned InProgress Completed Cancelled]
  }

  validates :description, :success_criteria, :due_at,
            presence: true

  validates :completed_at, presence: true,
            if: -> { status == "Completed" }

  validates :completion_evidence,
            length: { minimum: 10, maximum: 20_000 },
            if: -> { status == "Completed" }

  scope :outstanding, -> {
    where(status: %w[Planned InProgress])
  }

  scope :overdue, -> {
    outstanding.where("due_at < ?", Time.current)
  }
end
