module Itsm
  class SlaAssessment
    WARNING_RATIO = 0.8
    LOCK_ID = 7_202_612_040_502

    def self.call(now: Time.current)
      new(now: now).call
    end

    def initialize(now:)
      @now = now
    end

    def call
      unless Rails.env.development?
        raise AccessDenied, "Development operation only"
      end

      result = {
        examined: 0,
        created: 0,
        updated: 0,
        skipped: 0
      }

      ItsmTicket.transaction do
        locked = ItsmTicket.connection.select_value(
          "SELECT pg_try_advisory_xact_lock(#{LOCK_ID})"
        )

        unless locked
          result[:skipped] += 1
          next
        end

        ItsmTicket.where.not(status: %w[Closed Cancelled])
                  .find_each do |ticket|
          ticket.lock!
          result[:examined] += 1
          create_measurements!(ticket, result)
        end

        ItsmSlaMeasurement.where(
          status: %w[Running Breached]
        ).where(completed_at: nil).find_each do |measurement|
          ticket = ItsmTicket.lock.find(measurement.itsm_ticket_id)
          measurement.lock!

          if assess!(measurement, ticket)
            result[:updated] += 1
          end
        end
      end

      result
    end

    def self.warning?(measurement, now: Time.current)
      return false unless measurement.status == "Running"

      duration = measurement.due_at - measurement.started_at
      return false unless duration.positive?

      now < measurement.due_at &&
        (now - measurement.started_at) / duration >= WARNING_RATIO
    end

    private


    def create_measurements!(ticket, result)
      return if %w[Resolved Closed Cancelled].include?(ticket.status)

      result[:created] += SlaEnrolment.call(ticket: ticket)
    end

    def assess!(measurement, ticket)
      completion = measurement.metric == "Response" ?
        ticket.first_response_at : ticket.resolved_at

      if completion
        measurement.status =
          completion <= measurement.due_at ? "Met" : "Breached"

        measurement.completed_at = completion

      elsif ticket.status == "Cancelled"
        if measurement.status == "Running"
          measurement.status = "Cancelled"
        end

        measurement.completed_at = ticket.closed_at || @now

      elsif @now > measurement.due_at
        measurement.status = "Breached"
      end

      return false unless measurement.changed?

      measurement.save!
      true
    end
  end
end
