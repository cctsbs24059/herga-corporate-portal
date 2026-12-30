class CyberSecurityObservation < ApplicationRecord
  belongs_to :cyber_assessment_run

  has_many :cyber_observation_resolutions,
           dependent: :restrict_with_exception

  validates :fingerprint, presence: true,
            uniqueness: {
              scope: :cyber_assessment_run_id
            }

  validates :identity_type, inclusion: {
    in: %w[canonical_key fqdn ci_id]
  }

  validates :asset_identity, :vulnerability_reference,
            :title, presence: true,
            length: { maximum: 255 }

  validates :description, :remediation_guidance,
            :evidence, presence: true,
            length: { maximum: 20_000 }

  validates :cvss_score, numericality: {
    greater_than_or_equal_to: 0,
    less_than_or_equal_to: 10
  }, allow_nil: true

  def latest_resolution
    cyber_observation_resolutions
      .order(resolved_at: :desc, id: :desc).first
  end

  before_update { throw :abort }
  before_destroy { throw :abort }
end
