# frozen_string_literal: true

module Cmdb
  class ServiceDependencyGovernance
    def self.approve!(**)
      raise ArgumentError,
            "Legacy dependency approval is disabled. " \
            "Use the authenticated CMDB governance interface."
    end
  end
end
