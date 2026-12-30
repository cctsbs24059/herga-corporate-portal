# frozen_string_literal: true

class DirectoryConfigurationAudit < ApplicationRecord
  belongs_to :directory_forest
  belongs_to :directory_domain, optional: true
  validate :domain_matches_forest
  validates :actor_id, presence: true
  validates :action_name, inclusion: { in: %w[create update] }
  validates :changeset, presence: true
  before_update { throw :abort }
  before_destroy { throw :abort }
  private

  def domain_matches_forest
    if directory_domain && directory_domain.directory_forest_id != directory_forest_id
      errors.add(:directory_domain, "must belong to the audited forest")
    end
  end
end
