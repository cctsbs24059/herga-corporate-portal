module Cybersecurity
  class Authorization
    class AccessDenied < StandardError; end

    PERMISSIONS = {
      read: %i[
        portal_admin infrastructure_admin security_admin auditor
      ],
      manage: %i[
        portal_admin infrastructure_admin security_admin
      ],
      approve: %i[portal_admin security_admin]
    }.freeze

    def self.authorize!(actor:, roles:, permission:)
      allowed = PERMISSIONS.fetch(permission)

      unless actor&.persisted? &&
             User.exists?(actor.id) &&
             (Array(roles).map(&:to_sym) & allowed).any?
        raise AccessDenied, "Cybersecurity access denied"
      end

      true
    end
  end
end
