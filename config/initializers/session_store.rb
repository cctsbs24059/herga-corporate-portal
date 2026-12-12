# frozen_string_literal: true

# HERGA Corporate Portal session security configuration.
# Devise continues to enforce its existing inactivity timeout.

Rails.application.config.session_store(
  :cookie_store,
  key: "_herga_portal_session",
  httponly: true,
  same_site: :lax,
  secure: Rails.application.config.force_ssl == true
)
