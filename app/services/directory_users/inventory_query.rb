# frozen_string_literal: true

module DirectoryUsers
  class InventoryQuery
    class QueryError < StandardError; end

    MAX_SEARCH_LENGTH = 256
    DEFAULT_PAGE = 1
    DEFAULT_PER_PAGE = 25
    MAX_PAGE = 10_000
    MAX_DOMAIN_ID = 9_223_372_036_854_775_807

    ALLOWED_PAGE_SIZES = [ 25, 50, 100 ].freeze

    SEARCH_ATTRIBUTES = %w[
      sam_account_name
      user_principal_name
      display_name
      given_name
      surname
      email
      department
    ].freeze

    LIFECYCLE_STATUSES = %w[
      Active Missing Retired
    ].freeze

    DISCOVERY_STATUSES = %w[
      Pending Running Successful Partial Failed
    ].freeze

    SECURITY_ATTRIBUTES = %i[
      account_enabled
      account_locked
      account_expired
      password_expired
      password_never_expires
      password_change_required
      password_not_required
      smartcard_required
    ].freeze

    ACCOUNT_TYPES = [
      "Normal",
      "Interdomain Trust",
      "Other",
      "Unknown"
    ].freeze

    ACCOUNT_TYPE_SQL = {
      "Normal" => [
        "user_account_control IS NOT NULL",
        "(user_account_control & 512) <> 0",
        "(user_account_control & 14592) = 0"
      ].join(" AND "),
      "Interdomain Trust" => [
        "user_account_control IS NOT NULL",
        "(user_account_control & 2048) <> 0"
      ].join(" AND "),
      "Other" => [
        "user_account_control IS NOT NULL",
        "(user_account_control & 2048) = 0",
        "((user_account_control & 512) = 0 OR (user_account_control & 12544) <> 0)"
      ].join(" AND "),
      "Unknown" => "user_account_control IS NULL"
    }.transform_values(&:freeze).freeze

    attr_reader :search_term,
                :domain_id,
                :page,
                :per_page,
                :status,
                :discovery_status,
                :account_type,
                :security_filters

    def initialize(
      search: nil,
      domain_id: nil,
      page: nil,
      per_page: nil,
      status: nil,
      discovery_status: nil,
      account_type: nil,
      account_enabled: nil,
      account_locked: nil,
      account_expired: nil,
      password_expired: nil,
      password_never_expires: nil,
      password_change_required: nil,
      password_not_required: nil,
      smartcard_required: nil
    )
      @search_term = normalise_search(search)
      @domain_id = normalise_domain_id(domain_id)
      @page = normalise_page(page)
      @per_page = normalise_per_page(per_page)

      @status = normalise_choice(
        status,
        LIFECYCLE_STATUSES,
        "Inventory status"
      )

      @discovery_status = normalise_choice(
        discovery_status,
        DISCOVERY_STATUSES,
        "Discovery status"
      )

      @account_type = normalise_choice(
        account_type,
        ACCOUNT_TYPES,
        "Account type"
      )

      raw_filters = {
        account_enabled: account_enabled,
        account_locked: account_locked,
        account_expired: account_expired,
        password_expired: password_expired,
        password_never_expires: password_never_expires,
        password_change_required: password_change_required,
        password_not_required: password_not_required,
        smartcard_required: smartcard_required
      }

      @security_filters = normalise_security_filters(
        raw_filters
      ).freeze
    end

    def call
      relation = DirectoryUser.all

      relation = apply_domain_filter(relation)
      relation = apply_search(relation)
      relation = apply_lifecycle_filters(relation)
      relation = apply_security_filters(relation)
      relation = apply_account_type_filter(relation)

      apply_ordering(relation)
    end

    def paginated
      call.paginate(
        page: page,
        per_page: per_page
      )
    end

    def statistics
      relation = call.reorder(nil)

      {
        total: relation.count,
        active: relation.where(status: "Active").count,
        missing: relation.where(status: "Missing").count,
        retired: relation.where(status: "Retired").count,
        enabled: relation.where(account_enabled: true).count,
        disabled: relation.where(account_enabled: false).count,
        unknown: relation.where(account_enabled: nil).count,
        locked: relation.where(account_locked: true).count,
        expired: relation.where(account_expired: true).count
      }.freeze
    end

    def security_statistics
      relation = call.reorder(nil)

      SECURITY_ATTRIBUTES.to_h do |attribute|
        distribution = relation.group(attribute).count

        values = {
          true: distribution.fetch(true, 0),
          false: distribution.fetch(false, 0),
          unknown: distribution.fetch(nil, 0)
        }.freeze

        [ attribute, values ]
      end.freeze
    end

    def account_type_statistics
      relation = call.reorder(nil)

      ACCOUNT_TYPES.to_h do |type|
        [
          type,
          relation.where(ACCOUNT_TYPE_SQL.fetch(type)).count
        ]
      end.freeze
    end

    private

    def normalise_search(value)
      return nil if value.nil?

      unless value.is_a?(String)
        raise QueryError, "Search must be a string"
      end

      unless value.valid_encoding?
        raise QueryError, "Search contains invalid encoding"
      end

      if value.include?("\u0000")
        raise QueryError, "Search contains invalid characters"
      end

      term = value.strip

      return nil if term.empty?

      if term.length > MAX_SEARCH_LENGTH
        raise QueryError, "Search exceeds maximum permitted length"
      end

      term.freeze
    end

    def blank_parameter?(value)
      value.nil? ||
        (value.is_a?(String) &&
          value.valid_encoding? &&
          value.strip.empty?)
    end

    def positive_integer(value, label:, maximum:)
      number =
        case value
        when Integer
          value
        when String
          unless value.valid_encoding? &&
                 value.bytesize <= 19 &&
                 value.match?(/\A[0-9]+\z/)
            raise QueryError, "#{label} must be a positive integer"
          end

          value.to_i
        else
          raise QueryError, "#{label} must be a positive integer"
        end

      unless number.between?(1, maximum)
        raise QueryError, "#{label} is outside the permitted range"
      end

      number
    end

    def normalise_domain_id(value)
      return nil if blank_parameter?(value)

      id = positive_integer(
        value,
        label: "Directory domain",
        maximum: MAX_DOMAIN_ID
      )

      unless DirectoryDomain.exists?(id: id)
        raise QueryError, "Directory domain does not exist"
      end

      id
    end

    def normalise_page(value)
      return DEFAULT_PAGE if blank_parameter?(value)

      positive_integer(
        value,
        label: "Page",
        maximum: MAX_PAGE
      )
    end

    def normalise_per_page(value)
      return DEFAULT_PER_PAGE if blank_parameter?(value)

      size = positive_integer(
        value,
        label: "Page size",
        maximum: ALLOWED_PAGE_SIZES.max
      )

      unless ALLOWED_PAGE_SIZES.include?(size)
        raise QueryError, "Page size is not permitted"
      end

      size
    end

    def normalise_choice(value, allowed, label)
      return nil if blank_parameter?(value)

      unless value.is_a?(String) && value.valid_encoding?
        raise QueryError, "#{label} is invalid"
      end

      selected = allowed.find do |choice|
        choice.casecmp?(value.strip)
      end

      unless selected
        raise QueryError, "#{label} is not permitted"
      end

      selected.dup.freeze
    end

    def normalise_security_filters(filters)
      filters.each_with_object({}) do |(attribute, value), result|
        next if blank_parameter?(value)

        case value
        when true, "true"
          result[attribute] = true
        when false, "false"
          result[attribute] = false
        when "unknown"
          result[attribute] = nil
        else
          raise QueryError, "#{attribute} filter is invalid"
        end
      end
    end

    def apply_domain_filter(relation)
      return relation if domain_id.nil?

      relation.where(directory_domain_id: domain_id)
    end

    def apply_search(relation)
      return relation if search_term.nil?

      escaped = ActiveRecord::Base.sanitize_sql_like(
        search_term,
        "!"
      )

      pattern = "%#{escaped}%"

      predicates = SEARCH_ATTRIBUTES.map do |attribute|
        "directory_users.#{attribute} ILIKE :pattern ESCAPE '!'"
      end

      relation.where(
        predicates.join(" OR "),
        pattern: pattern
      )
    end

    def apply_lifecycle_filters(relation)
      relation = relation.where(status: status) if status

      if discovery_status
        relation = relation.where(
          discovery_status: discovery_status
        )
      end

      relation
    end

    def apply_security_filters(relation)
      return relation if security_filters.empty?

      relation.where(security_filters)
    end

    def apply_account_type_filter(relation)
      return relation if account_type.nil?

      relation.where(
        ACCOUNT_TYPE_SQL.fetch(account_type)
      )
    end

    def apply_ordering(relation)
      relation.order(
        Arel.sql("LOWER(directory_users.display_name) ASC NULLS LAST"),
        Arel.sql("LOWER(directory_users.sam_account_name) ASC"),
        directory_domain_id: :asc,
        id: :asc
      )
    end
  end
end
