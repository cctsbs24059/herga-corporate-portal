class CyberPatchVerification < ApplicationRecord
  belongs_to :cyber_patch_exposure
  belongs_to :verified_by, class_name: "User"

  validates :result, inclusion: { in: %w[Passed Failed] }
  validates :evidence, length: { in: 10..20_000 }
  validates :verified_at, presence: true

  before_update { throw :abort }
  before_destroy { throw :abort }
end
