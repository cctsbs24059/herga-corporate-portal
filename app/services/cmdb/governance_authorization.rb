# frozen_string_literal: true

module Cmdb
  class GovernanceAuthorization
    class AccessDenied < StandardError; end

    PERMISSION = :infrastructure_manage

    def self.authorize!(actor:, roles:)
      unless GovernanceEnvironmentPolicy.allowed?
        raise AccessDenied, "Governance operations are disabled in this environment"
      end

      unless actor.is_a?(User) &&
             actor.persisted? &&
             User.exists?(actor.id)
        raise AccessDenied, "Valid application user required"
      end

      recognised_roles = normalize_roles(roles)

      unless PortalAuthorization.allowed?(
        roles: recognised_roles,
        permission: PERMISSION
      )
        raise AccessDenied,
              "Infrastructure management permission required"
      end

      true
    end

    def self.normalize_roles(roles)
      return [] unless roles.is_a?(Array)

      roles.filter_map do |role|
        next unless role.is_a?(String) || role.is_a?(Symbol)

        PortalAuthorization::ROLES.find do |recognised|
          recognised.to_s == role.to_s
        end
      end.uniq.freeze
    end
  end
end
