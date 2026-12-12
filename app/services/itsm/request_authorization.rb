module Itsm
  class RequestAuthorization
    SELF_SERVICE_ROLES = %i[
      portal_admin infrastructure_admin
      security_admin auditor employee
    ].freeze

    def self.authorize!(actor:, roles:, permission:)
      unless GovernanceEnvironmentPolicy.allowed? &&
             actor.is_a?(User) &&
             actor.persisted? &&
             User.exists?(actor.id)
        raise AccessDenied, "Invalid request actor"
      end

      allowed = case permission
      when :self_service
        Array(roles).any? { |role|
          SELF_SERVICE_ROLES.include?(role)
        }
      when :read
        PortalAuthorization.allowed?(
          roles: roles, permission: :itsm_read
        )
      when :manage, :approve, :catalogue
        PortalAuthorization.allowed?(
          roles: roles, permission: :itsm_manage
        )
      else
        false
      end

      raise AccessDenied, "Request access denied" unless allowed

      true
    end
  end
end
