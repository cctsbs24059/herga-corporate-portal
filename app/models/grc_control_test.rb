class GrcControlTest < ApplicationRecord
  RESULTS = %w[
    Effective PartiallyEffective Ineffective Inconclusive
  ].freeze

  belongs_to :grc_control_test_plan
  belongs_to :performed_by, class_name: "User"

  has_one :grc_assurance_review, dependent: :restrict_with_exception
  has_one :grc_finding, dependent: :restrict_with_exception

  delegate :grc_control, to: :grc_control_test_plan

  before_validation on: :create do
    self.test_number ||= "TST-#{SecureRandom.uuid.upcase}"
  end

  validates :test_number, presence: true, uniqueness: true
  validates :result, inclusion: { in: RESULTS }
  validates :period_start, :period_end, :performed_at, presence: true

  validates :population_size, :sample_size,
    numericality: { only_integer: true, greater_than: 0 }

  validates :exception_count,
    numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  validates :evidence, :conclusion, :limitations,
    presence: true, length: { minimum: 10, maximum: 20_000 }

  validate :valid_sample
  validate :valid_period

  scope :recent, -> { order(performed_at: :desc, id: :desc) }

  before_update { throw :abort }
  before_destroy { throw :abort }

  def adverse?
    %w[PartiallyEffective Ineffective].include?(result)
  end

  private

  def valid_sample
    return unless [ population_size, sample_size, exception_count ].all?

    if sample_size > population_size || exception_count > sample_size
      errors.add(:sample_size, "invalid population or exception count")
    end

    if result == "Effective" && exception_count.positive?
      errors.add(:result, "effective tests cannot contain exceptions")
    end
  end

  def valid_period
    return unless period_start && period_end

    if period_end < period_start || period_end > Date.current
      errors.add(:period_end, "invalid testing period")
    end
  end
end
