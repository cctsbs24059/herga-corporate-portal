class CyberVerification < ApplicationRecord
  RESULTS = %w[Passed Failed].freeze

  belongs_to :cyber_finding
  belongs_to :verified_by, class_name: "User"

  validates :result, inclusion: { in: RESULTS }
  validates :evidence, presence: true,
            length: { minimum: 10, maximum: 20_000 }
  validates :verified_at, presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
