# frozen_string_literal: true

module Grc
  class Authorization
    def self.authorize!(actor:, roles:, permission:)
      unless GovernanceEnvironmentPolicy.allowed? &&
             actor.is_a?(User) &&
             actor.persisted? &&
             User.exists?(actor.id) &&
             roles.is_a?(Array) &&
             %i[grc_read grc_manage grc_approve grc_administer].include?(permission) &&
             PortalAuthorization.allowed?(roles: roles, permission: permission)
        raise AccessDenied, "GRC access denied"
      end

      true
    end
  end
end
