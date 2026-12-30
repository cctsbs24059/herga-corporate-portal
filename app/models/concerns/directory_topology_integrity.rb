# frozen_string_literal: true

module DirectoryTopologyIntegrity
  extend ActiveSupport::Concern

  included do
    case name
    when "DirectoryForest"
      has_many :directory_sites, dependent: :restrict_with_error
      has_many :directory_subnets, dependent: :restrict_with_error
      has_many :directory_domain_controllers, through: :directory_domains
      has_many :infrastructure_assets, through: :directory_domains
      has_many :directory_discovery_runs, dependent: :restrict_with_error
    when "DirectoryDomain"
      has_many :directory_domain_controllers, dependent: :restrict_with_error
      has_many :infrastructure_assets, dependent: :restrict_with_error
      validate :protect_domain_topology
    when "DirectorySite"
      has_many :directory_subnets, dependent: :restrict_with_error
      has_many :infrastructure_assets, dependent: :restrict_with_error
      validate :protect_site_topology
    when "DirectorySubnet"
      has_many :infrastructure_assets, dependent: :restrict_with_error
      validate :protect_subnet_topology
    when "DirectoryDomainController"
      validate :protect_controller_topology
    end
  end

  private

  def protect_domain_topology
    return unless persisted?

    # A registered AD domain is a stable identity, not a movable container.
    if will_save_change_to_directory_forest_id?
      errors.add(:directory_forest, "cannot be changed after domain registration")
    end

    if will_save_change_to_dns_name? && child_domains.exists?
      errors.add(:dns_name, "cannot change while child domains are registered")
    end

    if will_save_change_to_domain_type? &&
       (child_domains.exists? || infrastructure_assets.exists? || directory_domain_controllers.exists?)
      errors.add(:domain_type, "cannot change while dependent records exist")
    end
  end

  def protect_site_topology
    return unless persisted? && will_save_change_to_directory_forest_id?
    return unless directory_subnets.exists? || infrastructure_assets.exists?

    errors.add(:directory_forest, "cannot change while subnets or assets are associated")
  end

  def protect_subnet_topology
    return unless persisted?
    return unless will_save_change_to_directory_forest_id? ||
                  will_save_change_to_directory_site_id? ||
                  will_save_change_to_network?

    if will_save_change_to_directory_forest_id? && infrastructure_assets.exists?
      errors.add(:directory_forest, "cannot change while assets are associated")
    end

    if will_save_change_to_directory_site_id? && directory_site_id.present? &&
       infrastructure_assets.where.not(directory_site_id: nil)
                            .where.not(directory_site_id: directory_site_id).exists?
      errors.add(:directory_site, "conflicts with associated infrastructure sites")
    end

    if will_save_change_to_network?
      infrastructure_assets.where.not(ip_address: [ nil, "" ]).find_each do |asset|
        next if contains_address?(asset.ip_address)

        errors.add(:network, "would exclude infrastructure asset #{asset.id}")
        break
      end
    end
  end

  def protect_controller_topology
    asset = infrastructure_asset
    return unless asset

    if asset.directory_domain_id.present? && asset.directory_domain_id != directory_domain_id
      errors.add(:directory_domain, "must match the linked infrastructure domain")
    end

    if asset.directory_site_id.present? && directory_site_id.present? &&
       asset.directory_site_id != directory_site_id
      errors.add(:directory_site, "must match the linked infrastructure site")
    end

    forest_id = directory_domain&.directory_forest_id
    [ asset.directory_site, asset.directory_subnet ].compact.each do |record|
      next if record.directory_forest_id == forest_id

      errors.add(:infrastructure_asset, "must belong to the same directory forest")
      break
    end

    if directory_site_id.present? && asset.directory_subnet&.directory_site_id.present? &&
       asset.directory_subnet.directory_site_id != directory_site_id
      errors.add(:directory_site, "must match the linked infrastructure subnet site")
    end
  end
end
