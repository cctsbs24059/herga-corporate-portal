# frozen_string_literal: true

require "set"

module EnterpriseMonitoring
  class BusinessServiceReadiness
    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )

      unless Array(roles).map(&:to_s).include?("portal_admin")
        raise Authorization::AccessDenied,
              "Business service governance requires portal administrator access"
      end
    end

    def self.assess(
      status:,
      criticality:,
      dependency_count:,
      active_dependency_count:,
      invalid_dependency_count:,
      monitored_dependency_count:,
      business_owner: nil,
      technical_owner: nil,
      support_group: nil,
      recovery_time_minutes: nil,
      recovery_point_minutes: nil
    )
      blockers = []
      observations = []

      if !%w[Critical High Medium Low].include?(criticality.to_s)
        blockers << "Business criticality not established"
      end

      {
        "Business owner" => business_owner,
        "Technical owner" => technical_owner,
        "Support group" => support_group
      }.each do |label, value|
        blockers << "#{label} not established" if value.to_s.strip.empty?
      end

      {
        "Recovery Time Objective" => recovery_time_minutes,
        "Recovery Point Objective" => recovery_point_minutes
      }.each do |label, value|
        unless value.is_a?(Integer) && value >= 0
          blockers << "#{label} not established or invalid"
        end
      end

      if dependency_count.zero?
        blockers << "No registered configuration dependencies"
      elsif active_dependency_count.zero?
        blockers << "No active configuration dependencies"
      end

      if invalid_dependency_count.positive?
        blockers << "Invalid or retired configuration dependencies"
      end

      if monitored_dependency_count.zero?
        observations << "No Microsoft monitoring linkage established"
      end

      if dependency_count > active_dependency_count
        observations << "Non-active dependencies require lifecycle review"
      end

      if status == "Active"
        classification = blockers.empty? ?
          "Active - baseline checks passed" :
          "Active - governance gaps identified"
      elsif status == "Planned"
        classification = blockers.empty? ?
          "Ready for governance review" :
          "Governance remediation required"
      else
        classification = "Lifecycle review required"
        observations << "Existing lifecycle state must be reviewed"
      end

      {
        classification: classification,
        blockers: blockers,
        observations: observations,
        baseline_checks_passed: blockers.empty?,
        activation_authorised: false
      }
    end

    # Links are potential dependency exposure, not proof of outage.
    # Preserve lifecycle status rather than silently activating records.

    def self.link_dependencies(root_id:, traversal:, dependencies:)
      nodes = [ {
        configuration_item_id: root_id,
        depth: 0,
        relationship_path: []
      } ] + traversal.fetch(:nodes)

      nodes.flat_map do |node|
        Array(
          dependencies[node.fetch(:configuration_item_id)]
        ).map do |dependency|
          dependency.merge(
            root_configuration_item_id: root_id,
            dependent_configuration_item_id:
              node.fetch(:configuration_item_id),
            depth: node.fetch(:depth),
            relationship_path: node.fetch(:relationship_path),
            linkage: node.fetch(:depth).zero? ? "Direct" : "Indirect"
          )
        end
      end.uniq
    end

    def call
      items = CmdbConfigurationItem
        .where(retired_at: nil)
        .where.not(status: "Retired")
        .pluck(:id, :name)
        .to_h

      monitored_ids = EnterpriseMonitoringTarget
        .joins(:enterprise_monitoring_profile)
        .where(
          active: true,
          enterprise_monitoring_profiles: {
            active: true,
            code: %w[WINDOWS-ENTERPRISE HYPERV-ENTERPRISE]
          }
        )
        .distinct
        .pluck(:cmdb_configuration_item_id)
        .sort

      edges = CmdbRelationship.active
        .joins(:cmdb_relationship_type)
        .where(
          cmdb_relationship_types: {
            active: true,
            directional: true,
            code: Cmdb::DependencyGraph::DEPENDENCY_TYPES
          }
        )
        .pluck(:id, :source_ci_id, :target_ci_id)
        .filter_map do |id, source, target|
          next unless items.key?(source) && items.key?(target)

          {
            relationship_id: id,
            dependent_ci_id: source,
            supporting_ci_id: target
          }
        end

      services = CmdbBusinessService.order(:id).to_a

      dependencies = CmdbServiceDependency
        .where(cmdb_business_service_id: services.map(&:id))
        .order(:id)
        .to_a

      by_service = dependencies.group_by(&:cmdb_business_service_id)

      dependency_index = dependencies.group_by(
        &:cmdb_configuration_item_id
      ).transform_values do |records|
        records.map do |record|
          {
            dependency_id: record.id,
            business_service_id: record.cmdb_business_service_id,
            dependency_status: record.status,
            dependency_type: record.dependency_type
          }
        end
      end

      traversals = monitored_ids.filter_map do |id|
        next unless items.key?(id)

        BusinessImpact.traverse(
          root_id: id,
          edges: edges
        )
      end

      links = traversals.flat_map do |traversal|
        self.class.link_dependencies(
          root_id: traversal.fetch(:root_id),
          traversal: traversal,
          dependencies: dependency_index
        )
      end

      links_by_service = links.group_by do |link|
        link.fetch(:business_service_id)
      end

      rows = services.map do |service|
        records = Array(by_service[service.id])
        service_links = Array(links_by_service[service.id])

        active_records = records.select do |record|
          record.status == "Active"
        end

        invalid_records = records.reject do |record|
          items.key?(record.cmdb_configuration_item_id)
        end

        readiness = self.class.assess(
          status: service.status,
          criticality: service.criticality,
          dependency_count: records.size,
          active_dependency_count: active_records.size,
          invalid_dependency_count: invalid_records.size,
          business_owner: service.business_owner,
          technical_owner: service.technical_owner,
          support_group: service.support_group,
          recovery_time_minutes: service.recovery_time_minutes,
          recovery_point_minutes: service.recovery_point_minutes,
          monitored_dependency_count: service_links.map do |link|
            link.fetch(:dependency_id)
          end.uniq.size
        )

        {
          id: service.id,
          name: service.name,
          status: service.status,
          criticality: service.criticality,
          business_owner: service.business_owner,
          technical_owner: service.technical_owner,
          support_group: service.support_group,
          recovery_time_minutes: service.recovery_time_minutes,
          recovery_point_minutes: service.recovery_point_minutes,
          dependency_count: records.size,
          active_dependency_count: active_records.size,
          dependency_status_distribution:
            records.group_by(&:status).transform_values(&:size),
          dependency_type_distribution:
            records.group_by(&:dependency_type).transform_values(&:size),
          invalid_dependency_count: invalid_records.size,
          monitored_dependency_count: service_links.map do |link|
            link.fetch(:dependency_id)
          end.uniq.size,
          direct_monitoring_links: service_links.count do |link|
            link[:linkage] == "Direct"
          end,
          indirect_monitoring_links: service_links.count do |link|
            link[:linkage] == "Indirect"
          end,
          monitored_configuration_items: service_links.map do |link|
            link.fetch(:root_configuration_item_id)
          end.uniq.sort.map do |id|
            { id: id, name: items[id] }
          end,
          readiness: readiness
        }
      end

      {
        generated_at: Time.current,
        services: rows,
        dependency_links: links,
        monitored_configuration_item_ids: monitored_ids,
        traversal_truncated: traversals.any? do |traversal|
          traversal.fetch(:truncated)
        end,
        summary: {
          registered_services: rows.size,
          active_services: rows.count do |row|
            row[:status] == "Active"
          end,
          non_active_services: rows.count do |row|
            row[:status] != "Active"
          end,
          registered_dependencies: dependencies.size,
          active_dependencies: dependencies.count do |record|
            record.status == "Active"
          end,
          services_ready_for_review: rows.count do |row|
            row.dig(:readiness, :classification) ==
              "Ready for governance review"
          end,
          services_with_governance_blockers: rows.count do |row|
            row.dig(:readiness, :blockers).any?
          end,
          services_with_monitoring_linkage: rows.count do |row|
            row[:monitored_dependency_count].positive?
          end,
          monitoring_link_count: links.size,
          lifecycle_distribution:
            rows.group_by { |row| row[:status] }
                .transform_values(&:size)
        },
        activation_authorised: false,
        confirmed_service_outage: false,
        automatic_incident_creation: false
      }
    end
  end
end
