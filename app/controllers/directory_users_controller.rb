
# frozen_string_literal: true

class DirectoryUsersController < ApplicationController
  before_action :require_portal_administrator

  PER_PAGE = 25

  def index
    query = params[:q].to_s.strip.first(100)

    filters = {}
    filters[:q] = query if query.present?

    redirect_to enterprise_directory_users_path(filters),
                status: :found
  end

  def show
    directory = ActiveDirectory::UserDirectory.new

    @user = directory.find(params[:id])

    if @user.nil?
      redirect_to directory_users_path,
                  alert: "Directory user not found."
      return
    end

  rescue ActiveDirectory::UserDirectory::DirectoryError,
         Net::LDAP::Error,
         OpenSSL::SSL::SSLError,
         IOError,
         SystemCallError,
         Timeout::Error,
         KeyError => e

    Rails.logger.error(
      "Directory user lookup failed: #{e.class}: #{e.message}"
    )

    redirect_to directory_users_path,
                alert: "Active Directory is currently unavailable."
  end
end
