# frozen_string_literal: true

class SecurityAuditController < ApplicationController
  def index
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    @audit_sources = SecurityAudit::Access.sources(admin: portal_admin?) { |p| portal_can?(p) }
    return head :forbidden if @audit_sources.empty?
    return head :not_acceptable unless request.format.html?

    @page_title = "Security & Audit"
    @feed = SecurityAudit::Feed.new(@audit_sources, request.query_parameters)
    @feed.load_page
  rescue SecurityAudit::Feed::InvalidFilter => error
    @filter_error = error.message
    render :index, status: :bad_request
  end
end
