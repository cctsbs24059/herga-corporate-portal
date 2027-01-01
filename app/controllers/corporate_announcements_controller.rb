# frozen_string_literal: true

class CorporateAnnouncementsController < ApplicationController
  before_action -> { require_portal_permission(:portal_read) }
  after_action -> { response.headers["Cache-Control"] = "private, no-store" }

  def index
    scope = visible
    @category = params[:category].to_s
    scope = scope.where(category: @category) if CorporateAnnouncement::CATEGORIES.include?(@category)
    @page = params[:page].to_s.to_i.clamp(1, 100_000)
    rows = scope.offset((@page - 1) * 12).limit(13).to_a
    @more = rows.size > 12
    @announcements = rows.first(12)
    @announcement_receipts = CorporateAnnouncement.receipts_for(current_user, @announcements)
  end

  def show
    @announcement = visible.find_by(id: params[:id])
    return head :not_found unless @announcement

    @acknowledged = @announcement.receipts.exists?(user: current_user, revision: @announcement.lock_version)
  end

  def acknowledge
    CorporateAnnouncement.transaction do
      item = visible.lock.find_by(id: params[:id])
      return head :not_found unless item
      return head :conflict unless item.requires_acknowledgement? &&
        item.lock_version.to_s == params[:revision] && item.status == "Live"

      item.receipts.find_or_create_by!(user: current_user, revision: item.lock_version)
    end
    redirect_to corporate_announcement_path(params[:id]), notice: "Acknowledgement recorded.", status: :see_other
  end

  private

  def visible
    CorporateAnnouncement.visible_to(current_portal_roles)
  end
end
