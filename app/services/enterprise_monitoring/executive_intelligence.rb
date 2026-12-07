# frozen_string_literal: true

module EnterpriseMonitoring
  class ExecutiveIntelligence
    ROLES = %w[portal_admin].freeze

    def initialize(actor:, roles:)
      Authorization.authorize!(
        actor: actor,
        roles: roles,
        permission: :read
      )

      unless (Array(roles).map(&:to_s) & ROLES).any?
        raise Authorization::AccessDenied,
              "Executive reporting requires portal administrator access"
      end

      @actor = actor
      @roles = roles
    end

    def self.review_state(current:, severity:, existing_incident:)
      return "Historical evidence - refresh required" unless current

      if existing_incident
        return "Review existing incident"
      end

      return "Human incident assessment required" if severity == "Critical"

      "Operational investigation required"
    end

    def call
      estate = EstateAnalytics.new.call
      performance = PerformanceAnalytics.new.call

      exceptions = []

      Array(estate.fetch(:storage)).each do |row|
        value = row[:utilisation]
        next if value.nil? || value < 85

        exceptions << {
          configuration_item_id: row.fetch(:ci_id),
          name: row.fetch(:name),
          target_id: row.fetch(:target_id),
          metric: "disk.utilisation",
          dimension: row.fetch(:volume),
          value: value,
          unit: "percent",
          observed_at: row[:observed_at],
          current: row.fetch(:current),
          severity: value >= 95 ? "Critical" : "Warning"
        }
      end

      Array(estate.fetch(:resources)).each do |row|
        value = row[:value]
        next if value.nil? || value < 80

        exceptions << {
          configuration_item_id: row.fetch(:ci_id),
          name: row.fetch(:name),
          target_id: row.fetch(:target_id),
          metric: row[:metric] || row[:resource] || "Resource utilisation",
          dimension: "",
          value: value,
          unit: "percent",
          observed_at: row[:observed_at],
          current: row.fetch(:current),
          severity: value >= 95 ? "Critical" : "Warning"
        }
      end

      exceptions = exceptions.uniq do |row|
        row.values_at(
          :configuration_item_id,
          :target_id,
          :metric,
          :dimension
        )
      end

      root_ids = exceptions.map do |row|
        row.fetch(:configuration_item_id)
      end.uniq

      impact = BusinessImpact.new(
        actor: @actor,
        roles: @roles
      ).call(configuration_item_ids: root_ids)

      assessments = impact.fetch(:assessments)

      open_incidents = ItsmTicket
        .where(ticket_type: "Incident")
        .where.not(status: %w[Resolved Closed Cancelled])

      incident_links = ItsmTicketCi
        .where(cmdb_configuration_item_id: root_ids)
        .where(itsm_ticket_id: open_incidents.select(:id))
        .pluck(:cmdb_configuration_item_id, :itsm_ticket_id)
        .group_by(&:first)

      exceptions.each do |row|
        ci_id = row.fetch(:configuration_item_id)

        service_ids = assessments.select do |assessment|
          assessment.fetch(:root_configuration_item_id) == ci_id
        end.map do |assessment|
          assessment.fetch(:business_service_id)
        end.uniq

        ticket_ids = Array(incident_links[ci_id]).map(&:last)

        if service_ids.any?
          ticket_ids += open_incidents.where(
            cmdb_business_service_id: service_ids
          ).pluck(:id)
        end

        row[:related_business_service_ids] = service_ids
        row[:related_incident_ids] = ticket_ids.uniq.sort

        row[:review_state] = self.class.review_state(
          current: row.fetch(:current),
          severity: row.fetch(:severity),
          existing_incident: ticket_ids.any?
        )

        row[:incident_creation_authorised] = false
      end

      exceptions.sort_by! do |row|
        [
          row.fetch(:current) ? 0 : 1,
          row.fetch(:severity) == "Critical" ? 0 : 1,
          -row.fetch(:value)
        ]
      end

      services = assessments.group_by do |row|
        row.fetch(:business_service_id)
      end.map do |id, rows|
        supporting_ids = rows.map do |row|
          row.fetch(:root_configuration_item_id)
        end.uniq

        current_exception = exceptions.any? do |row|
          supporting_ids.include?(row.fetch(:configuration_item_id)) &&
            row.fetch(:current)
        end

        {
          business_service_id: id,
          name: rows.first.fetch(:business_service_name),
          criticality: rows.first.fetch(:business_criticality),
          supporting_configuration_item_ids: supporting_ids,
          direct_links: rows.count { |row| row[:linkage] == "Direct" },
          indirect_links: rows.count { |row| row[:linkage] == "Indirect" },
          classification: current_exception ?
            "Potential current impact" :
            "Historical dependency exposure",
          confirmed_outage: false
        }
      end

      {
        generated_at: Time.current,
        estate_summary: estate.fetch(:summary),
        performance_summary: performance.fetch(:summary),
        exceptions: exceptions,
        business_impact: impact,
        business_services: services,
        summary: {
          active_business_services: CmdbBusinessService.active.count,
          open_itsm_incidents: open_incidents.count,
          exception_count: exceptions.size,
          current_exceptions: exceptions.count { |row| row[:current] },
          historical_exceptions: exceptions.count { |row| !row[:current] },
          current_critical_exceptions: exceptions.count do |row|
            row[:current] && row[:severity] == "Critical"
          end,
          potential_current_service_impacts: services.count do |row|
            row[:classification] == "Potential current impact"
          end,
          historical_service_exposures: services.count do |row|
            row[:classification] == "Historical dependency exposure"
          end,
          incident_review_candidates: exceptions.select do |row|
            row[:review_state] == "Human incident assessment required"
          end.map { |row| row[:configuration_item_id] }.uniq.size
        },
        contractual_sla_status: "Not established",
        confirmed_service_availability: "Not established",
        automatic_incident_creation: false,
        unattended_orchestration: false
      }
    end
  end
end
