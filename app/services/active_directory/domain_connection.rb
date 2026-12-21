
# frozen_string_literal: true

require "net/ldap"
require "openssl"
require "resolv"
require "open3"
require "timeout"

module ActiveDirectory
  class DomainConnection
    LDAP_PORT = 636
    CONNECT_TIMEOUT = 5
    DNS_TIMEOUT = 5
    OPERATION_TIMEOUT = 30
    MAX_ENDPOINTS = 12
    ENDPOINT_FAILURE_COOLDOWN = 60
    ENDPOINT_SUCCESS_TTL = 300
    MAX_FAILOVER_PASSES = 2
    FAILOVER_RETRY_DELAY = 1

    DNS_NAME_PATTERN =
      /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

    class ConnectionError < StandardError; end
    class ConfigurationError < ConnectionError; end
    class ResolutionError < ConnectionError; end
    class BindError < ConnectionError; end
    class InfrastructureBindError < BindError; end
    class NamingContextError < ConnectionError; end
    class SearchError < ConnectionError; end

    Endpoint = Struct.new(
      :hostname,
      :port,
      :priority,
      :weight,
      keyword_init: true
    )

    attr_reader :domain_name, :base_dn

    def initialize(
      domain:,
      resolver: nil,
      ldap_factory: nil
    )
      unless domain.is_a?(DirectoryDomain) && domain.persisted?
        raise ConfigurationError,
              "A registered directory domain is required"
      end

      @domain = domain

      @domain_name =
        domain.dns_name.to_s.strip.downcase

      unless DNS_NAME_PATTERN.match?(@domain_name)
        raise ConfigurationError,
              "Invalid directory domain DNS name"
      end

      @base_dn = @domain_name
        .split(".")
        .map { |label| "DC=#{label}" }
        .join(",")

      @resolver = resolver

      @endpoint_health = {}
      @preferred_endpoint = nil

      @ldap_factory =
        ldap_factory || ->(options) { Net::LDAP.new(options) }
    end

    # --------------------------------------------------------
    # DISCOVERY ELIGIBILITY
    # --------------------------------------------------------

    def discovery_ready?
      @domain.reload.discovery_ready?
    end

    # --------------------------------------------------------
    # DOMAIN CONTROLLER ENDPOINT RESOLUTION
    # --------------------------------------------------------

    def endpoints
      records = resolve_srv_records

      candidates = records.filter_map do |record|
        hostname = record.target.to_s
          .sub(/\.\z/, "")
          .downcase

        next unless DNS_NAME_PATTERN.match?(hostname)

        next unless hostname.end_with?(
          ".#{domain_name}"
        )

        next unless record.port.to_i == 389

        Endpoint.new(
          hostname: hostname,
          port: LDAP_PORT,
          priority: record.priority.to_i,
          weight: record.weight.to_i
        ).freeze
      end

      candidates = candidates
        .sort_by do |endpoint|
          [
            endpoint.priority,
            -endpoint.weight,
            endpoint.hostname
          ]
        end
        .uniq(&:hostname)
        .first(MAX_ENDPOINTS)

      if candidates.empty?
        raise ResolutionError,
              "No eligible domain controllers found"
      end

      candidates.freeze
    end

    # --------------------------------------------------------
    # CONNECTION VERIFICATION
    # --------------------------------------------------------

    def verify!
      execute do |_session, endpoint|
        {
          domain: domain_name,
          hostname: endpoint.hostname,
          port: endpoint.port,
          naming_context: base_dn,
          encrypted: true
        }.freeze
      end
    end

    # --------------------------------------------------------
    # READ-ONLY DIRECTORY SEARCH
    # --------------------------------------------------------


    # --------------------------------------------------------
    # CONTROLLED LDAP ATTRIBUTE VALIDATION
    # --------------------------------------------------------
    def valid_search_attribute?(attribute)
      return false unless attribute.is_a?(String)

      return true if attribute.match?(
        /\A[a-zA-Z][a-zA-Z0-9-]*\z/
      )

      match = /\Amember;range=(0|[1-9][0-9]{0,9})-(\*|0|[1-9][0-9]{0,9})\z/i.match(
        attribute
      )

      return false unless match

      first = Integer(match[1], 10)

      return false if first > 2_147_483_647

      return true if match[2] == "*"

      last = Integer(match[2], 10)

      last >= first && last <= 2_147_483_647
    end

    private :valid_search_attribute?

    def search(
      filter:,
      attributes:,
      base: base_dn,
      scope: Net::LDAP::SearchScope_WholeSubtree,
      size: 0
    )
      unless filter.is_a?(Net::LDAP::Filter)
        raise ConfigurationError,
              "An LDAP filter is required"
      end

      unless attributes.is_a?(Array) &&
             attributes.any? &&
             attributes.all? do |attribute|
               valid_search_attribute?(attribute)
             end

        raise ConfigurationError,
              "Invalid LDAP search attributes"
      end

      unless valid_search_base?(base, scope: scope)
        raise ConfigurationError,
              "Search base is outside the registered domain"
      end

      unless [
        Net::LDAP::SearchScope_BaseObject,
        Net::LDAP::SearchScope_SingleLevel,
        Net::LDAP::SearchScope_WholeSubtree
      ].include?(scope)
        raise ConfigurationError,
              "Invalid LDAP search scope"
      end

      unless size.is_a?(Integer) && size >= 0
        raise ConfigurationError,
              "Invalid LDAP search size"
      end

      execute do |session, _endpoint|
        entries = session.search(
          base: base,
          filter: filter,
          attributes: attributes,
          scope: scope,
          size: size,
          time: OPERATION_TIMEOUT
        )

        result = session.get_operation_result

        unless entries.is_a?(Array) &&
               result &&
               result.code == 0

          code = result ? result.code.to_i : -1

          raise SearchError,
                "Domain directory search unsuccessful (LDAP code #{code})"
        end

        entries
      end
    end

    # Execute a read-only sequence against one LDAP session.
    # Failover restarts the entire sequence, never a partial range.
    def consistent_search_sequence
      raise ArgumentError, "A search block is required" unless block_given?

      execute do |session, endpoint|
        reader = lambda do |filter:, attributes:, base:,
                            scope: Net::LDAP::SearchScope_BaseObject|
          unless filter.is_a?(Net::LDAP::Filter)
            raise ConfigurationError, "Invalid LDAP filter"
          end

          unless attributes.is_a?(Array) &&
                 attributes.any? &&
                 attributes.all? { |attribute| valid_search_attribute?(attribute) }
            raise ConfigurationError, "Invalid LDAP attributes"
          end

          unless valid_search_base?(base, scope: scope)
            raise ConfigurationError, "Invalid LDAP search boundary"
          end

          entries = session.search(
            base: base,
            filter: filter,
            attributes: attributes,
            scope: scope,
            size: 0,
            time: OPERATION_TIMEOUT
          )

          result = session.get_operation_result

          unless entries.is_a?(Array) &&
                 result &&
                 result.code == 0
            code = result ? result.code.to_i : -1

            raise SearchError,
                  "Domain directory search unsuccessful (LDAP code #{code})"
          end

          entries
        end

        yield reader, endpoint.hostname
      end
    end

    private

    # --------------------------------------------------------
    # DNS SRV LOOKUP
    # --------------------------------------------------------

    def resolve_srv_records
      query =
        "_ldap._tcp.dc._msdcs.#{domain_name}"

      if @resolver
        return Timeout.timeout(DNS_TIMEOUT) do
          @resolver.getresources(
            query,
            Resolv::DNS::Resource::IN::SRV
          )
        end
      end

      records = begin
        Timeout.timeout(DNS_TIMEOUT) do
          Resolv::DNS.open do |dns|
            dns.timeouts = DNS_TIMEOUT

            dns.getresources(
              query,
              Resolv::DNS::Resource::IN::SRV
            )
          end
        end

      rescue Timeout::Error,
             Resolv::ResolvError,
             IOError,
             SystemCallError

        []
      end

      return records unless records.empty?

      Rails.logger.info(
        "[ActiveDirectory] Using system DNS fallback for #{domain_name}"
      )

      resolve_srv_records_with_dig(query)

    rescue Timeout::Error,
           Resolv::ResolvError,
           IOError,
           SystemCallError

      raise ResolutionError,
            "Domain controller DNS resolution failed"
    end

    # System DNS fallback for Active Directory SRV resolution.
    # Existing endpoint validation remains authoritative.
    def resolve_srv_records_with_dig(query)
      output, _error, status = Open3.capture3(
        "dig",
        "+short",
        "+time=3",
        "+tries=1",
        "+bufsize=1232",
        query,
        "SRV"
      )

      unless status.success?
        raise ResolutionError,
              "System DNS fallback failed"
      end

      records = output.lines.filter_map do |line|
        fields = line.strip.split

        next unless fields.length == 4

        priority, weight, port, target = fields

        numeric_fields = [ priority, weight, port ]

        next unless numeric_fields.all? do |value|
          value.match?(/\A[0-9]{1,5}\z/)
        end

        priority = priority.to_i
        weight = weight.to_i
        port = port.to_i

        next unless priority.between?(0, 65_535)
        next unless weight.between?(0, 65_535)
        next unless port.between?(1, 65_535)
        next if target == "."

        next unless target.match?(
          /\A[a-zA-Z0-9][a-zA-Z0-9.-]*\.?\z/
        )

        Resolv::DNS::Resource::IN::SRV.new(
          priority,
          weight,
          port,
          Resolv::DNS::Name.create(target)
        )
      end

      if records.empty?
        raise ResolutionError,
              "System DNS fallback returned no SRV records"
      end

      records
    end

    # --------------------------------------------------------
    # SERVICE ACCOUNT CONFIGURATION
    # --------------------------------------------------------

    def credentials
      username =
        ENV["HERGA_AD_SERVICE_USER"].to_s.strip

      password =
        ENV["HERGA_AD_SERVICE_PASSWORD"].to_s

      if username.empty? || password.empty?
        raise ConfigurationError,
              "Directory service credentials are unavailable"
      end

      {
        username: username,
        password: password
      }
    end

    # --------------------------------------------------------
    # SECURE LDAP CONNECTION OPTIONS
    # --------------------------------------------------------

    # Development-only home lab certificate verification exception.
    # LDAPS encryption remains enabled.
    # Certificate verification remains mandatory outside development.
    def skip_certificate_verification?
      Rails.env.development? &&
        ENV["HERGA_LDAP_SKIP_CERT_VERIFY"] == "true"
    end

    def connection_options(endpoint, credentials)
      {
        host: endpoint.hostname,
        port: endpoint.port,

        connect_timeout: CONNECT_TIMEOUT,

        encryption: {
          method: :simple_tls,

          tls_options: {
            verify_mode: skip_certificate_verification? ?
              OpenSSL::SSL::VERIFY_NONE :
              OpenSSL::SSL::VERIFY_PEER,
            verify_hostname: !skip_certificate_verification?
          }
        },

        auth: {
          method: :simple,
          username: credentials.fetch(:username),
          password: credentials.fetch(:password)
        }
      }
    end

    # --------------------------------------------------------
    # CONNECTION EXECUTION AND FAILOVER
    # --------------------------------------------------------

    def execute
      unless discovery_ready?
        raise ConfigurationError,
              "Directory discovery is not enabled"
      end

      account = credentials
      candidates = endpoints

      prune_endpoint_health!(candidates)

      failures = []
      attempted = 0

      MAX_FAILOVER_PASSES.times do |pass_index|
        ordered = ordered_endpoints(candidates)

        ordered.each do |endpoint|
          attempted += 1

          begin
            operation_completed = false
            operation_value = nil

            Timeout.timeout(OPERATION_TIMEOUT) do
              ldap = @ldap_factory.call(
                connection_options(endpoint, account)
              )

              ldap.open do |session|
                result = session.get_operation_result

                unless result && result.code == 0
                  validate_bind_failure!(result)
                end

                verify_naming_context!(session)

                operation_value = yield session, endpoint
                operation_completed = true
              end
            end

            unless operation_completed
              raise ConnectionError,
                    "LDAP session did not complete"
            end

            record_endpoint_success!(endpoint)

            return operation_value

          rescue InfrastructureBindError => error
            record_endpoint_failure!(endpoint)

            failures << [
              endpoint.hostname,
              error.class.name,
              "ldap_code=49",
              "ad_subcode=51f"
            ].join(" ")

            log_endpoint_failure(
              endpoint,
              error,
              pass_index + 1,
              "ldap_code=49 ad_subcode=51f"
            )

          rescue BindError
            # Invalid or unclassified credentials must not
            # be retried against additional controllers.
            raise

          rescue ConfigurationError, ResolutionError
            raise

          rescue ConnectionError,
                 Net::LDAP::Error,
                 OpenSSL::SSL::SSLError,
                 Timeout::Error,
                 SocketError,
                 IOError,
                 SystemCallError => error

            record_endpoint_failure!(endpoint)

            diagnostic = safe_endpoint_diagnostic(error)

            failures << [
              endpoint.hostname,
              error.class.name,
              diagnostic
            ].compact.join(" ")

            log_endpoint_failure(
              endpoint,
              error,
              pass_index + 1,
              diagnostic
            )
          end
        end

        break if pass_index + 1 >= MAX_FAILOVER_PASSES

        # A second pass provides bounded recovery from
        # transient connection or operation failures.
        sleep FAILOVER_RETRY_DELAY
      end

      raise ConnectionError,
            [
              "No eligible domain controller completed the operation",
              "domain=#{domain_name}",
              "attempts=#{attempted}",
              "failures=#{failures.join(' | ')}"
            ].join("; ")
    end

    # --------------------------------------------------------
    # INSTANCE-LEVEL DOMAIN CONTROLLER HEALTH
    # --------------------------------------------------------

    def monotonic_time
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def prune_endpoint_health!(candidates)
      eligible = candidates.map(&:hostname)

      @endpoint_health.delete_if do |hostname, _state|
        !eligible.include?(hostname)
      end

      unless eligible.include?(@preferred_endpoint)
        @preferred_endpoint = nil
      end
    end

    def ordered_endpoints(candidates)
      now = monotonic_time

      candidates.sort_by do |endpoint|
        state = @endpoint_health.fetch(endpoint.hostname, {})

        last_failure = state[:last_failure]
        last_success = state[:last_success]

        cooling_down =
          last_failure &&
          now - last_failure < ENDPOINT_FAILURE_COOLDOWN

        preferred =
          endpoint.hostname == @preferred_endpoint &&
          last_success &&
          now - last_success < ENDPOINT_SUCCESS_TTL

        [
          cooling_down ? 1 : 0,
          preferred ? 0 : 1,
          state.fetch(:consecutive_failures, 0),
          endpoint.priority,
          -endpoint.weight,
          endpoint.hostname
        ]
      end
    end

    def record_endpoint_success!(endpoint)
      @endpoint_health[endpoint.hostname] = {
        last_success: monotonic_time,
        consecutive_failures: 0
      }

      @preferred_endpoint = endpoint.hostname
    end

    def record_endpoint_failure!(endpoint)
      state = @endpoint_health.fetch(endpoint.hostname, {})

      @endpoint_health[endpoint.hostname] = {
        last_success: state[:last_success],
        last_failure: monotonic_time,
        consecutive_failures:
          state.fetch(:consecutive_failures, 0) + 1
      }

      if @preferred_endpoint == endpoint.hostname
        @preferred_endpoint = nil
      end
    end

    # Never include credentials, raw LDAP responses or
    # distinguished names in connection diagnostics.
    def safe_endpoint_diagnostic(error)
      return nil unless error.is_a?(SearchError)

      code = error.message[/\(LDAP code (-?\d+)\)/, 1]

      code ? "ldap_code=#{code}" : nil
    end

    def log_endpoint_failure(endpoint, error, pass_number, diagnostic)
      Rails.logger.warn(
        [
          "Directory connection attempt failed",
          "domain=#{domain_name}",
          "endpoint=#{endpoint.hostname}",
          "pass=#{pass_number}",
          "error=#{error.class.name}",
          diagnostic,
          "action=failover"
        ].compact.join(" ")
      )
    end

    # --------------------------------------------------------
    # ROOTDSE NAMING CONTEXT VERIFICATION
    # --------------------------------------------------------

    def validate_bind_failure!(result)
      diagnostic =
        if result.respond_to?(:error_message)
          result.error_message.to_s
        else
          ""
        end

      subcode = diagnostic[
        /\bdata\s+([0-9a-f]+)\b/i, 1
      ].to_s.downcase

      if result && result.code.to_i == 49 &&
         subcode == "51f"

        raise InfrastructureBindError,
              "Directory authentication server unavailable"
      end

      raise BindError,
            "Directory service bind rejected"
    end

    def verify_naming_context!(session)
      entries = session.search(
        base: "",
        scope: Net::LDAP::SearchScope_BaseObject,
        filter: Net::LDAP::Filter.present("objectClass"),
        attributes: %w[defaultNamingContext],
        size: 1,
        time: CONNECT_TIMEOUT
      )

      result = session.get_operation_result

      unless result &&
             result.code == 0 &&
             entries.is_a?(Array) &&
             entries.length == 1

        raise NamingContextError,
              "Domain naming context could not be verified"
      end

      actual = Array(
        entries.first[:defaultnamingcontext]
      ).first.to_s

      unless actual.casecmp?(base_dn)
        raise NamingContextError,
              "Domain controller naming context mismatch"
      end

      true
    end

    # --------------------------------------------------------
    # SEARCH BOUNDARY VALIDATION
    # --------------------------------------------------------

    def valid_search_base?(value, scope:)
      return false unless value.is_a?(String)
      return false unless value.valid_encoding?
      return false if value.empty?
      return false if value.match?(/[\x00-\x1f\x7f]/)

      # Preserve existing domain-root search behaviour.
      return true if value.casecmp?(base_dn)

      # Descendant searches are restricted to individual
      # directory objects, not arbitrary subtree searches.
      return false unless scope == Net::LDAP::SearchScope_BaseObject

      components = split_search_dn(value)

      return false unless components

      domain_components = base_dn.split(",")

      return false unless components.size > domain_components.size

      suffix = components.last(domain_components.size)

      return false unless suffix.zip(domain_components).all? do |actual, expected|
        actual.casecmp?(expected)
      end

      relative_components =
        components.first(components.size - domain_components.size)

      # Only conventional AD CN and OU relative names are
      # supported. Additional DC components, configuration
      # naming contexts and ambiguous RDN forms are rejected.
      return false unless relative_components.all? do |component|
        valid_object_rdn?(component)
      end

      # The configuration naming context is not part of
      # ordinary domain-object discovery.
      return false if relative_components.last.casecmp?("CN=Configuration")

      true
    end

    def split_search_dn(value)
      components = []
      current = +""
      escaped = false

      value.each_char do |character|
        if escaped
          current << character
          escaped = false
        elsif character == "\\"
          current << character
          escaped = true
        elsif character == ","
          return nil if current.empty?

          components << current
          current = +""
        else
          current << character
        end
      end

      return nil if escaped || current.empty?

      components << current
      components
    end

    def valid_object_rdn?(component)
      match = /\A(?:CN|OU)=(.+)\z/i.match(component)

      return false unless match

      value = match[1]

      # Conservative single-valued RDN syntax.
      # Hex escapes and multivalued RDNs are intentionally
      # excluded from this initial implementation.
      return false if value.start_with?(" ", "#")
      return false if value.end_with?(" ") &&
                      !value.end_with?("\\ ")

      value.match?(/\A(?:\\[ ,+"\\<>;=#]|[^\\,+"<>;=\x00-\x1f\x7f])+\z/)
    end
  end
end
