# frozen_string_literal: true

module Admin
  class CorporateAnnouncementsController < ::ApplicationController
    before_action :require_portal_administrator
    before_action :load_notice, only: %i[show edit update archive]
    after_action -> { response.headers["Cache-Control"] = "private, no-store" }

    def index
      @page = params[:page].to_s.to_i.clamp(1, 100_000)
      scope = CorporateAnnouncement.order(updated_at: :desc, id: :desc)
      @archived = params[:scope] == "archived"
      scope = @archived ? scope.where.not(archived_at: nil) : scope.where(archived_at: nil)
      rows = scope.offset((@page - 1) * 20).limit(21).to_a
      @more = rows.size > 20
      @announcements = rows.first(20)
    end

    def show
      @history = @announcement.events.includes(:actor).order(revision: :desc)
      @counts = @announcement.receipts.group(:revision).count
    end

    def new
      @announcement = CorporateAnnouncement.new(category: "Corporate")
    end

    def create
      @announcement = CorporateAnnouncement.new
      save_form(:new)
    end

    def edit
      redirect_to admin_corporate_announcement_path(@announcement) if @announcement.archived_at
    end

    def update
      return conflict unless editable?

      save_form(:edit)
    end

    def archive
      return conflict unless editable?

      CorporateAnnouncement.transaction do
        @announcement.update!(archived_at: Time.current)
        @announcement.record_revision!(current_user, "Archived")
      end
      redirect_to admin_corporate_announcements_path, notice: "Announcement archived.", status: :see_other
    rescue ActiveRecord::StaleObjectError
      conflict
    end

    private

    def load_notice
      @announcement = CorporateAnnouncement.find(params[:id])
    end

    def editable?
      !@announcement.archived_at && params[:revision] == @announcement.lock_version.to_s
    end

    def conflict
      redirect_to admin_corporate_announcement_path(@announcement),
        alert: "This announcement has changed. Review the current version before editing.", status: :see_other
    end

    def save_form(view)
      input = params.require(:corporate_announcement)
      @announcement.assign_attributes(input.permit(:title, :body, :priority, :audience, :category, :requires_acknowledgement))
      @publication = input[:publication]
      raise ActionController::BadRequest unless %w[draft publish].include?(@publication)

      @announcement.published_at = @publication == "publish" ? (utc_time(input, :published_at) || Time.current.change(usec: 0)) : nil
      @announcement.expires_at = utc_time(input, :expires_at)
      return render(view, status: :unprocessable_entity) if @announcement.errors.any? || !@announcement.valid?

      if @announcement.new_record? || @announcement.has_changes_to_save?
        action = @announcement.new_record? ? "Created" : "Edited"
        CorporateAnnouncement.transaction do
          @announcement.save!
          @announcement.record_revision!(current_user, action)
        end
      end
      redirect_to admin_corporate_announcement_path(@announcement),
        notice: "Announcement saved. Status: #{@announcement.status.downcase}.", status: :see_other
    rescue ActiveRecord::StaleObjectError
      conflict
    rescue ActiveRecord::RecordInvalid => error
      raise unless error.record.equal?(@announcement)

      render view, status: :unprocessable_entity
    end

    # A bad date must never turn a scheduled message into an immediate broadcast.
    def utc_time(input, field)
      raw = input[field]
      return nil if raw.nil? || raw == ""
      raise ArgumentError unless raw.is_a?(String) && raw.match?(/\A\d{4}-\d\d-\d\dT\d\d:\d\d(:\d\d(\.\d{1,6})?)?\z/)

      DateTime.iso8601(raw + "Z").to_time.utc
    rescue ArgumentError
      @announcement.errors.add(field, "must be a valid UTC date and time")
      nil
    end
  end
end
