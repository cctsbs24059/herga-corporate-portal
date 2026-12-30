module EnterpriseMonitoring
  class Authorization
    class AccessDenied < StandardError; end

    PERMISSIONS = {
      read: %i[portal_admin infrastructure_admin security_admin auditor],
      manage: %i[portal_admin infrastructure_admin],
      approve: %i[portal_admin infrastructure_admin]
    }.freeze

    def self.authorize!(actor:, roles:, permission:)
      valid = actor&.persisted? &&
              User.exists?(actor.id) &&
              (Array(roles).map(&:to_sym) &
                PERMISSIONS.fetch(permission)).any?

      raise AccessDenied, "Monitoring access denied" unless valid
      true
    end
  end
end
