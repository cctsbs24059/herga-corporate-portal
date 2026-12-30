module Itsm
  class PriorityMatrix
    MATRIX = {
      "High" => {
        "High" => "P1",
        "Medium" => "P2",
        "Low" => "P3"
      }.freeze,
      "Medium" => {
        "High" => "P2",
        "Medium" => "P3",
        "Low" => "P4"
      }.freeze,
      "Low" => {
        "High" => "P3",
        "Medium" => "P4",
        "Low" => "P5"
      }.freeze
    }.freeze

    def self.call(impact:, urgency:)
      MATRIX.fetch(impact).fetch(urgency)
    rescue KeyError
      raise ArgumentError, "Invalid impact or urgency"
    end
  end
end
