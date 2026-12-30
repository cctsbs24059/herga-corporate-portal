module Itsm
  class Authorization
    def self.authorize!(actor:, roles:, manage: false)
      unless GovernanceEnvironmentPolicy.allowed?
        raise AccessDenied, "ITSM operations are disabled in this environment"
      end

      unless actor.is_a?(User) &&
             actor.persisted? &&
             User.exists?(actor.id)
        raise AccessDenied, "Authenticated portal user required"
      end

      unless roles.is_a?(Array)
        raise AccessDenied, "Invalid role context"
      end

      permission = manage ? :itsm_manage : :itsm_read

      unless PortalAuthorization.allowed?(
        roles: roles,
        permission: permission
      )
        raise AccessDenied, "ITSM permission denied"
      end

      true
    end
  end
end
