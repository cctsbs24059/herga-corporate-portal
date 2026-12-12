# frozen_string_literal: true

# Initial compatibility policy.
# Enforcement follows authenticated browser validation.

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src :self, :https, :data
    policy.img_src :self, :https, :data
    policy.object_src :none
    policy.script_src :self
    policy.style_src :self, :https
    policy.connect_src :self
    policy.base_uri :self
    policy.form_action :self
    policy.frame_ancestors :self
  end

  config.content_security_policy_report_only = true
end
