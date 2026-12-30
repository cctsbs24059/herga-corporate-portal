module Itsm
  class LifecyclePolicy
    TRANSITIONS = {
      "New" => %w[Assigned InProgress Cancelled],
      "Assigned" => %w[InProgress Pending Cancelled],
      "InProgress" => %w[Pending Resolved Cancelled],
      "Pending" => %w[InProgress Cancelled],
      "Resolved" => %w[InProgress Closed],
      "Closed" => [],
      "Cancelled" => []
    }.transform_values(&:freeze).freeze

    def self.allowed?(from:, to:)
      TRANSITIONS.fetch(from, []).include?(to)
    end

    def self.available(status)
      TRANSITIONS.fetch(status, [])
    end

    def self.terminal?(status)
      %w[Closed Cancelled].include?(status)
    end
  end
end
