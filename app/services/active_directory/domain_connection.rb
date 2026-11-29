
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
               attribute.is_a?(String) &&
                 attribute.match?(/\A[a-zA-Z][a-zA-Z0-9-]*\z/)
             end

        raise ConfigurationError,
              "Invalid LDAP search attributes"
      end

      unless valid_search_base?(base)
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

          raise SearchError,
                "Domain directory search unsuccessful"
        end

        entries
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

        numeric_fields = [priority, weight, port]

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
      infrastructure_bind_failures = 0

      candidates.each do |endpoint|
        begin
          return Timeout.timeout(OPERATION_TIMEOUT) do
            ldap = @ldap_factory.call(
              connection_options(endpoint, account)
            )

            ldap.open do |session|
              result = session.get_operation_result

              unless result && result.code == 0
                validate_bind_failure!(result)
              end

              verify_naming_context!(session)

              yield session, endpoint
            end
          end

        rescue InfrastructureBindError
          Rails.logger.warn(
            [
              "Directory authentication infrastructure unavailable",
              "domain=#{domain_name}",
              "endpoint=#{endpoint.hostname}",
              "ldap_code=49",
              "ad_subcode=51f",
              "action=failover"
            ].join(" ")
          )

          infrastructure_bind_failures += 1

          if infrastructure_bind_failures >= candidates.length
            raise ConnectionError,
                  "Directory authentication infrastructure failover limit reached"
          end

          next

        rescue BindError
          # Do not retry invalid or unclassified credentials.
          raise

        rescue NamingContextError,
               SearchError,
               Net::LDAP::Error,
               OpenSSL::SSL::SSLError,
               Timeout::Error,
               SocketError,
               IOError,
               SystemCallError => error

          Rails.logger.warn(
            "Directory connection attempt failed: " \
            "#{error.class.name}"
          )
        end
      end

      raise ConnectionError,
            "No eligible domain controller completed the operation"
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

    def valid_search_base?(value)
      # Initially restrict callers to the domain naming
      # context itself. Subtree searches remain supported.
      #
      # Arbitrary distinguished-name search bases are
      # deliberately excluded until DN parsing and
      # configuration-partition access are implemented.

      value.is_a?(String) &&
        value.casecmp?(base_dn)
    end
  end
end
