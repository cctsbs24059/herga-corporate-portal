module Itsm
  class Authorization
    def self.authorize!(actor:, roles:, manage: false)
      unless Rails.env.development?
        raise AccessDenied, "Development operation only"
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
