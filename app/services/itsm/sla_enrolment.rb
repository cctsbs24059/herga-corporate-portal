module Itsm
  class SlaEnrolment
    def self.call(ticket:)
      return 0 unless Rails.env.development?

      created = 0

      ticket.with_lock do
        next if ticket.itsm_sla_measurements.exists?

        policy = ItsmSlaPolicy.active.find_by(
          ticket_type: ticket.ticket_type,
          priority: ticket.priority
        )

        next unless policy

        {
          "Response" => policy.response_minutes,
          "Resolution" => policy.resolution_minutes
        }.each do |metric, minutes|
          ticket.itsm_sla_measurements.create!(
            itsm_sla_policy: policy,
            metric: metric,
            status: "Running",
            started_at: ticket.opened_at,
            due_at: ticket.opened_at + minutes.minutes
          )

          created += 1
        end
      end

      created
    end
  end
end
