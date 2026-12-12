module Changes
  class Authorization
    def self.authorize!(actor:, roles:, permission: :change_read)
      unless GovernanceEnvironmentPolicy.allowed? &&
             actor.is_a?(User) &&
             actor.persisted? &&
             User.exists?(actor.id) &&
             roles.is_a?(Array) &&
             %i[change_read change_manage change_approve].include?(permission) &&
             PortalAuthorization.allowed?(roles: roles, permission: permission)

        raise AccessDenied, "Change management permission denied"
      end

      true
    end
  end
end
