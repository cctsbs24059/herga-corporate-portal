# frozen_string_literal: true

require "date"
require "time"

module SecurityAudit
  # Read only projected fields. Never instantiate full audit rows or load payloads.
  class Feed
    PAGE_SIZE = 25
    InvalidFilter = Class.new(ArgumentError)
    Event = Data.define(:time, :source, :id, :action, :actor, :target)

    attr_reader :filters, :events, :older, :newer

    def initialize(sources, query)
      @allowed = sources.keys
      @query = query
      @filters = {}
      @events = []
    end

    def load_page
      validate!
      rows = @selected.flat_map { |source| fetch(source) }
      rows.sort_by! { |row| [row.time, row.source, row.id] }
      rows.reverse! unless @backwards
      overflow = rows.size > PAGE_SIZE
      rows = rows.take(PAGE_SIZE)
      rows.reverse! if @backwards
      resolve_directory_actors(rows)
      return if events.empty?

      @older = cursor(events.last) if @backwards || overflow
      @newer = cursor(events.first) if @backwards ? overflow : @edge
    end

    private

    def value(key, limit)
      raw = @query.fetch(key, "")
      unless raw.is_a?(String) && raw.valid_encoding? && raw.size <= limit &&
             !raw.match?(/[[:cntrl:]]/)
        raise InvalidFilter, "Use a single value for each filter."
      end

      raw.strip
    end

    def midnight(raw)
      return if raw.empty?

      unless raw.match?(/\A[1-9]\d{3}-\d\d-\d\d\z/)
        raise InvalidFilter, "Choose a valid calendar date."
      end

      date = Date.iso8601(raw)
      Time.utc(date.year, date.month, date.day)
    rescue Date::Error
      raise InvalidFilter, "Choose a valid calendar date."
    end

    def validate!
      source = value("source", 24)
      if @allowed.empty? || (!source.empty? && !@allowed.include?(source))
        raise InvalidFilter, "Choose an available event source."
      end
      @selected = source.empty? ? @allowed : [source]
      @filters = { source: source, actor: value("actor", 80),
                   from: value("from", 10), to: value("to", 10) }.reject { |_, v| v.empty? }
      @start = midnight(@filters[:from].to_s)
      last = midnight(@filters[:to].to_s)
      @finish = last + 86_400 if last
      if @start && @finish && @start >= @finish
        raise InvalidFilter, "The end date must be on or after the start date."
      end

      older = value("older", 90)
      newer = value("newer", 90)
      @backwards = !newer.empty?
      return if !@backwards && older.empty?

      error = "This page link is not valid. Clear the filters and try again."
      parts = (@backwards ? newer : older).split("~", -1)
      unless parts.size == 3 && @selected.include?(parts[1]) &&
             parts[2].match?(/\A[1-9]\d{0,18}\z/) && parts[2].to_i <= 9_223_372_036_854_775_807 &&
             !(@backwards && !older.empty?)
        raise InvalidFilter, error
      end
      time = Time.iso8601(parts[0]).utc
      raise InvalidFilter, error unless time.iso8601(6) == parts[0] && (1..9999).cover?(time.year)

      @edge = [time, parts[1], parts[2].to_i]
    rescue ArgumentError => ex
      raise if ex.is_a?(InvalidFilter)

      raise InvalidFilter, "Invalid page link. Clear the filters and try again."
    end

    def cursor(row)
      [row.time.utc.iso8601(6), row.source, row.id].join("~")
    end

    # Same total order in every query and in the merged page, including ties.
    def page_cut(scope, source)
      return scope unless @edge

      instant, stream, id = @edge
      if source == stream
        if @backwards
          scope.where("created_at > :t OR (created_at = :t AND id > :id)", t: instant, id: id)
        else
          scope.where("created_at < :t OR (created_at = :t AND id < :id)", t: instant, id: id)
        end
      elsif @backwards
        scope.where(source > stream ? "created_at >= ?" : "created_at > ?", instant)
      else
        scope.where(source < stream ? "created_at <= ?" : "created_at < ?", instant)
      end
    end

    def fetch(source)
      model, fields = case source
      when "directory"
        [DirectoryConfigurationAudit, %i[action_name actor_id directory_forest_id directory_domain_id]]
      when "retention"
        [Infrastructure::NotificationRetentionEvent, %i[action actor notification_retention_policy_id policy_version to_status]]
      when "hold"
        [Infrastructure::NotificationLegalHoldEvent, %i[action actor notification_legal_hold_id]]
      else
        raise InvalidFilter, "Unavailable event source."
      end

      scope = model.where.not(created_at: nil)
      scope = scope.where("created_at >= ?", @start) if @start
      scope = scope.where("created_at < ?", @finish) if @finish
      if filters[:actor]
        needle = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:actor], '!')}%"
        scope = if source == "directory"
          scope.where(actor_id: User.where("LOWER(username) LIKE LOWER(?) ESCAPE '!'", needle).select(:id))
        else
          scope.where("LOWER(actor) LIKE LOWER(?) ESCAPE '!'", needle)
        end
      end
      direction = @backwards ? :asc : :desc
      page_cut(scope, source).reorder(created_at: direction, id: direction)
        .limit(PAGE_SIZE + 1).pluck(:created_at, :id, *fields)
        .map do |time, id, action, actor, object, version, status|
          target = case source
          when "directory"
            version ? "Domain ##{version} · Forest ##{object}" : "Forest ##{object}"
          when "retention"
            "Policy ##{object} · v#{version} · #{status}"
          when "hold"
            "Legal hold ##{object}"
          end
          Event.new(time.utc, source, id, action.to_s.humanize, actor, target)
        end
    end

    def resolve_directory_actors(rows)
      ids = rows.filter_map { |row| row.actor if row.source == "directory" }.uniq
      names = ids.empty? ? {} : User.where(id: ids).pluck(:id, :username).to_h
      @events = rows.map do |row|
        next row unless row.source == "directory"

        row.with(actor: names[row.actor].presence || "User ##{row.actor}")
      end
    end
  end
end
