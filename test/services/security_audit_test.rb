# frozen_string_literal: true

require "test_helper"

class SecurityAuditTest < ActiveSupport::TestCase
  def sources(*roles)
    SecurityAudit::Access.sources(admin: roles.include?(:portal_admin)) do |permission|
      PortalAuthorization.allowed?(roles: roles, permission: permission)
    end
  end

  test "employee and unknown roles cannot open an audit stream" do
    assert_empty sources(:employee)
    assert_empty sources(:unrecognised)
    assert_empty sources
  end

  test "evidence events require administration as well as both governance permissions" do
    assert_equal %w[directory hold retention], sources(:portal_admin).keys.sort
    %i[security_admin auditor infrastructure_admin].each do |role|
      assert_equal ["directory"], sources(role).keys
    end
    %i[governance_read governance_evidence_read].each do |missing|
      scope = SecurityAudit::Access.sources(admin: true) { |permission| permission != missing }
      assert_equal ["directory"], scope.keys
    end
  end

  test "invalid sources and page cursors cannot select a hidden stream" do
    invalid = [{ "source" => "hold" }, { "source" => "retention" },
               { "older" => "2026-01-02T00:00:00.000000Z~hold~8" },
               { "newer" => "broken" }, { "actor" => ["a"] },
               { "from" => "2026-02-29" }, { "from" => "2026-01-03", "to" => "2026-01-02" }]
    invalid.each do |query|
      assert_raises(SecurityAudit::Feed::InvalidFilter) do
        SecurityAudit::Feed.new(sources(:auditor), query).load_page
      end
    end
  end

  test "read the current test schema with literal actor and UTC date filters" do
    feed = SecurityAudit::Feed.new(sources(:portal_admin),
      { "actor" => "sa01!_literal%", "from" => "2026-01-01", "to" => "2026-01-01" })
    feed.load_page
    assert_operator feed.events.size, :<=, SecurityAudit::Feed::PAGE_SIZE
    assert feed.events.all? { |event| event.time.utc? && event.time.to_date == Date.new(2026, 1, 1) }
  end

  test "page boundaries include all sources in order at a shared instant" do
    time = Time.utc(2026, 1, 1)
    events = %w[retention hold directory].flat_map do |source|
      (1..23).map { |id| SecurityAudit::Feed::Event.new(time, source, id, "Test", "Tester", "Example") }
    end
    fake = Class.new(SecurityAudit::Feed) do
      define_method(:fetch) do |source|
        values = events.select { |row| row.source == source }
        values.select! do |row|
          next true unless @edge

          order = [row.time, row.source, row.id] <=> @edge
          @backwards ? order.positive? : order.negative?
        end
        @backwards ? values : values.reverse
      end
      define_method(:resolve_directory_actors) { |rows| @events = rows }
    end
    streams = sources(:portal_admin)
    first = fake.new(streams, {}).tap(&:load_page)
    second = fake.new(streams, { "older" => first.older }).tap(&:load_page)
    third = fake.new(streams, { "older" => second.older }).tap(&:load_page)
    assert_nil first.newer
    assert_nil third.older
    assert_equal events.sort_by { |e| [e.time, e.source, e.id] }.reverse, first.events + second.events + third.events
    assert_equal first.events, fake.new(streams, { "newer" => second.newer }).tap(&:load_page).events
  end
end
