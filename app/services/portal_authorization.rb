# frozen_string_literal: true

# ============================================================
# HERGA CORPORATE PORTAL
# Centralised Role-Based Access Control
#
# Phase 2E.1a - Centralised RBAC
# Stage 5c.2  - Enterprise Directory Authorisation
#
# This service defines application permissions independently
# of Active Directory authentication and Devise sessions.
#
# It does not query Active Directory, modify User records
# or grant administrative privileges within Active Directory.
# ============================================================

class PortalAuthorization
  ROLE_PERMISSIONS = {
    portal_admin: %i[
      grc_read grc_manage grc_approve grc_administer
      change_read change_manage change_approve
      portal_read
      infrastructure_read itsm_read
      infrastructure_manage itsm_manage
      governance_read
      governance_manage
      governance_evidence_read
      portal_applications_manage
      directory_read
      directory_manage
      directory_discover
      directory_audit_read
    ],

    infrastructure_admin: %i[
      grc_read grc_manage
      change_read change_manage
      portal_read
      infrastructure_read itsm_read
      infrastructure_manage itsm_manage
      directory_read
      directory_manage
      directory_discover
      directory_audit_read
    ],

    security_admin: %i[
      grc_read grc_manage grc_approve
      change_read change_approve
      portal_read
      infrastructure_read itsm_read
      governance_read
      governance_manage
      governance_evidence_read
      directory_read
      directory_audit_read
    ],

    auditor: %i[
      grc_read
      change_read
      portal_read
      infrastructure_read itsm_read
      governance_read
      governance_evidence_read
      directory_read
      directory_audit_read
    ],

    employee: %i[
      portal_read
    ]
  }.transform_values { |permissions| permissions.freeze }.freeze

  ROLES = ROLE_PERMISSIONS.keys.freeze

  PERMISSIONS = ROLE_PERMISSIONS.values.flatten.uniq.freeze

  # ==========================================================
  # PERMISSION EVALUATION
  # ==========================================================

  # Return true only when at least one recognised role
  # explicitly grants the requested permission.
  #
  # Unknown roles and permissions always return false.
  # No implicit administrator fallback is permitted.

  def self.allowed?(roles:, permission:)
    return false unless PERMISSIONS.include?(permission)

    Array(roles).any? do |role|
      ROLE_PERMISSIONS.fetch(role, []).include?(permission)
    end
  end

  # ==========================================================
  # EFFECTIVE PERMISSIONS
  # ==========================================================

  # Return the effective permissions for a set of roles.
  #
  # Multiple recognised roles contribute their permissions.
  # Unknown roles contribute nothing.

  def self.permissions_for(roles:)
    Array(roles)
      .flat_map { |role| ROLE_PERMISSIONS.fetch(role, []) }
      .uniq
      .freeze
  end

  # ==========================================================
  # ROLE VALIDATION
  # ==========================================================

  def self.valid_role?(role)
    ROLES.include?(role)
  end

  # ==========================================================
  # PERMISSION VALIDATION
  # ==========================================================

  def self.valid_permission?(permission)
    PERMISSIONS.include?(permission)
  end
end
