# frozen_string_literal: true

require "test_helper"
require "securerandom"

class CorporateAnnouncementsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(username: "ca-#{SecureRandom.hex(6)}")
    sign_in @user
    @fields = { title: "Portal maintenance #{SecureRandom.hex(4)}", body: "Please save your work.",
      category: "Corporate", priority: "Critical", audience: "everyone", publication: "publish",
      requires_acknowledgement: "1" }
  end

  teardown { sign_out @user }

  test "employees cannot manage or publish even with a forged role" do
    as_role(:employee) do
      get admin_corporate_announcements_path
      assert_redirected_to root_path
      assert_no_difference "CorporateAnnouncement.count" do
        post admin_corporate_announcements_path, params: { roles: [ "portal_admin" ], corporate_announcement: @fields }
        assert_redirected_to root_path
      end
    end
  end

  test "role audience enforced on list, detail and acknowledgement" do
    item = publish(audience: "portal_admin")
    as_role(:employee) do
      get corporate_announcements_path
      assert_response :success
      assert_not_includes response.body, item.title
      get corporate_announcement_path(item)
      assert_response :not_found
      post acknowledge_corporate_announcement_path(item), params: { revision: 0 }
      assert_response :not_found
      assert_empty item.receipts
    end
    as_role(:employee, :portal_admin) do
      get corporate_announcement_path(item)
      assert_response :success
    end
  end

  test "draft, schedule, expiry and unknown roles exclude notices" do
    draft = publish(publication: "draft")
    start = 2.days.from_now.utc.change(usec: 0)
    item = publish(published_at: start.strftime("%FT%H:%M"), expires_at: (start + 1.hour).strftime("%FT%H:%M"))
    assert_equal "Draft", draft.status
    assert_equal "Scheduled", item.status
    assert_not CorporateAnnouncement.visible_to([ :employee ], at: start - 1.minute).exists?(item.id)
    assert CorporateAnnouncement.visible_to([ :employee ], at: item.published_at).exists?(item.id)
    assert_not CorporateAnnouncement.visible_to([], at: start).exists?(item.id)
    assert_not CorporateAnnouncement.visible_to([ :employee ], at: item.expires_at).exists?(item.id)
    as_role(:employee) do
      [ draft, item ].each do |hidden|
        get corporate_announcement_path(hidden)
        assert_response :not_found
      end
    end
  end

  test "invalid schedule or audience cannot result in publication" do
    as_role(:portal_admin) do
      assert_no_difference "CorporateAnnouncement.count" do
        [ { published_at: "invalid" }, { audience: "unknown-role" },
          { published_at: "2090-05-01T22:00", expires_at: "2090-05-01T21:59" } ].each do |changes|
          post admin_corporate_announcements_path, params: { corporate_announcement: @fields.merge(changes) }
          assert_equal 422, response.status
        end
      end
    end
  end

  test "read confirmation is personal, idempotent and tied to the revision" do
    item = publish(body: "<script>alert(1)</script>")
    as_role(:employee) do
      get corporate_announcement_path(item)
      assert_response :success
      assert_not_includes response.body, "<script>alert(1)</script>"
      2.times do
        post acknowledge_corporate_announcement_path(item), params: { revision: 0 }
        assert_redirected_to corporate_announcement_path(item)
      end
      assert_equal 1, item.receipts.count
      assert_equal @user, item.receipts.first.user
      get corporate_announcement_path(item)
      assert_includes response.body, "Acknowledged"
    end
    as_role(:portal_admin) do
      get edit_admin_corporate_announcement_path(item)
      assert_response :success
      patch admin_corporate_announcement_path(item), params: { revision: 0, corporate_announcement: @fields }
      assert_redirected_to admin_corporate_announcement_path(item)
      assert_equal 1, item.reload.lock_version
      assert_equal 2, item.events.count
      patch archive_admin_corporate_announcement_path(item), params: { revision: 0 }
      assert_nil item.reload.archived_at
    end
    as_role(:employee) do
      post acknowledge_corporate_announcement_path(item), params: { revision: 0 }
      assert_response :conflict
      get corporate_announcement_path(item)
      assert_includes response.body, "I have read this announcement"
    end
  end

  test "administration renders and archive preserves history but removes access" do
    item = publish
    as_role(:portal_admin) do
      get admin_corporate_announcements_path
      assert_response :success
      get new_admin_corporate_announcement_path
      assert_response :success
      get admin_corporate_announcement_path(item)
      assert_response :success
      patch archive_admin_corporate_announcement_path(item), params: { revision: 0 }
      assert_redirected_to admin_corporate_announcements_path
      assert_equal "Archived", item.reload.status
      assert_equal [ "Created", "Archived" ], item.events.order(:revision).pluck(:action)
      get corporate_announcement_path(item)
      assert_response :not_found
    end
  end

  test "a saved message records its actor and becomes visible exactly at publication" do
    item = publish
    assert_not CorporateAnnouncement.visible_to([ :employee ], at: item.published_at - 1.second).exists?(item.id)
    assert CorporateAnnouncement.visible_to([ :employee ], at: item.published_at).exists?(item.id)
    assert_equal @user, item.events.first.actor
    assert_equal item.title, item.events.first.snapshot.fetch("title")
  end

  test "dashboard shows a live announcement but hides an administrative draft" do
    item = publish
    draft = publish(title: "Private draft #{SecureRandom.hex(5)}", publication: "draft")
    as_role(:employee) do
      get root_path
      assert_response :success
      assert_includes response.body, corporate_announcements_path
      assert_not_includes response.body, draft.title
      assert_not_includes response.body, admin_corporate_announcements_path
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_includes response.body, item.title if CorporateAnnouncement.visible_to([ :employee ]).limit(3).include?(item)
    end
  end

  private

  def as_role(*roles, &block)
    ActiveDirectoryAuthenticator.stub(:current_roles, roles, &block)
  end

  def publish(**changes)
    as_role(:portal_admin) do
      post admin_corporate_announcements_path, params: { corporate_announcement: @fields.merge(changes) }
      assert_response :see_other
    end
    CorporateAnnouncement.find_by!(title: changes.fetch(:title, @fields[:title]), id: URI.parse(response.location).path.split("/").last)
  end
end
